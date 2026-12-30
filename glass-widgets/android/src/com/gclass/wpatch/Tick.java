package com.gclass.wpatch;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

/** 大小卡统一节拍：一次闹钟同时刷新两张卡，定在整分钟 + 400ms */
final class Tick {

    static final String ACTION = "com.arousx.gdbtu_kebiao.WIDGET_TICK";
    static final String ACTION_CATCHUP = "com.arousx.gdbtu_kebiao.WIDGET_CATCHUP";
    private static final int RC = 300;
    private static final int RC_CATCHUP = 302;
    private static final long MINUTE = 60000L;

    private Tick() {
    }

    static void schedule(Context c) {
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] small = mgr.getAppWidgetIds(new ComponentName(c, SmallProvider.class));
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if ((small == null || small.length == 0) && (big == null || big.length == 0)) {
            cancel(c);
            return;
        }
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am == null) {
            return;
        }
        long next = (System.currentTimeMillis() / MINUTE + 1) * MINUTE + 400;
        PendingIntent pi = pending(c);
        try {
            if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) {
                am.set(AlarmManager.RTC_WAKEUP, next, pi);
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi);
            }
        } catch (Throwable t) {
            try {
                am.set(AlarmManager.RTC_WAKEUP, next, pi);
            } catch (Throwable ignored) {
            }
        }
    }

    static void cancel(Context c) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am == null) {
            return;
        }
        try {
            am.cancel(pending(c));
        } catch (Throwable ignored) {
        }
    }

    /**
     * 动画窗口内被跳过的心跳，1 秒后一次性补刷。
     * 用独立 PendingIntent 的精确闹钟，不依赖进程存活；
     * 补刷走 refreshAll，动画窗口已过（760ms），不会再被跳过。
     */
    static void scheduleCatchup(Context c) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am == null) {
            return;
        }
        long at = System.currentTimeMillis() + 1000L;
        Intent intent = new Intent(c, TickReceiver.class);
        intent.setAction(ACTION_CATCHUP);
        PendingIntent pi = PendingIntent.getBroadcast(c, RC_CATCHUP, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        try {
            if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) {
                am.set(AlarmManager.RTC_WAKEUP, at, pi);
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi);
            }
        } catch (Throwable t) {
            try {
                am.set(AlarmManager.RTC_WAKEUP, at, pi);
            } catch (Throwable ignored) {
            }
        }
    }

    /** 只刷小卡（大卡的切页帧是轻量帧，不走整卡重建） */
    static void refreshSmall(Context c) {
        try {
            refreshSmallInner(c);
        } finally {
            // 异常也不能断闹钟链，否则倒计时冻结到下次打开 App
            schedule(c);
        }
    }

    private static void refreshSmallInner(Context c) {
        W.rollover(c);
        // 只看小卡自己的标记：全局信号记掉会让大卡的心跳兜底失效，
        // 只 peek 全局信号又会让信号待处理期间每次切页都强制重建小卡。
        // 小卡标记在交付成功后记录，同一轮深浅切换只绕指纹重建一次；
        // 大卡由心跳/Application 处理，最迟下一分钟恢复。
        int mode = W.uiMode(c);
        boolean smallChanged = W.smallUiModeChanged(c, mode);
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] small = mgr.getAppWidgetIds(new ComponentName(c, SmallProvider.class));
        boolean ok = refreshSmallIds(c, mgr, small, smallChanged);
        if (!smallChanged || ok) {
            W.noteSmallUiMode(c, mode);
        }
    }

    /**
     * 小卡文本指纹去重：文案没变不发帧（华为收到帧可能重建整卡闪烁）。
     * 倒计时文案每分钟变时照常发；静止文案（已下课/无课/待刷新）只发一次。
     * 指纹在帧下发后才写，失败下分钟重试。
     */
    /** 返回是否全部交付（指纹命中跳过也算交付）；单张失败不挡其余卡。 */
    static boolean refreshSmallIds(Context c, AppWidgetManager mgr, int[] small,
            boolean force) {
        if (small == null || small.length == 0) {
            return true;
        }
        String fp = SmallProvider.fingerprint(c);
        boolean ok = true;
        for (int id : small) {
            try {
                String last = W.prefs(c).getString("widget_small_fp_" + id, "");
                if (!force && fp.equals(last)) {
                    continue;
                }
                android.widget.RemoteViews v = SmallProvider.build(c);
                if (v == null) {
                    ok = false;
                    continue;
                }
                mgr.updateAppWidget(id, v);
                W.prefs(c).edit().putString("widget_small_fp_" + id, fp).commit();
            } catch (Throwable t) {
                ok = false;
            }
        }
        return ok;
    }

    static void refreshAll(Context c) {
        try {
            refreshAllInner(c, false);
        } finally {
            schedule(c);
        }
    }

    /**
     * 深色/浅色切换后强制整卡重建并重新通知两页列表。
     * 华为桌面收到旧 RemoteViews 会在新主题下保留空 ListView，
     * 必须发一帧新的全量 RemoteViews 才会重新绑定行数据。
     */
    static void refreshForUiMode(Context c, int mode) {
        try {
            refreshAllInner(c, true, mode);
        } finally {
            schedule(c);
        }
    }

    private static void refreshAllInner(Context c, boolean force) {
        refreshAllInner(c, force, W.uiMode(c));
    }

    private static void refreshAllInner(Context c, boolean force, int mode) {
        // 全局深浅信号先 peek、全部交付成功后才 note：提前记掉的话，
        // 中途一张卡抛异常（或只交付了子集），没恢复的大卡隐藏页
        // 就再等不到 force，只能等改课/缩放/下次切换。
        boolean uiModePending = W.uiModeChanged(c, mode);
        force = force || uiModePending;
        String dateBefore = W.prefs(c).getString("widget_list_date", "");
        W.rollover(c);
        // 翻篇那一分钟走全量静止帧：视图已重置回今日页，
        // partial 帧不碰 flipper，压不住昨晚停在明日页的画面。
        boolean rolledOver = !W.prefs(c).getString("widget_list_date", "")
                .equals(dateBefore == null ? "" : dateBefore);
        boolean fullFrame = force || rolledOver;
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] small = mgr.getAppWidgetIds(new ComponentName(c, SmallProvider.class));
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        boolean hasBig = big != null && big.length > 0;
        // 小卡按自己的标记决定要不要绕指纹，不跟全局 force 重复重建。
        boolean smallChanged = W.smallUiModeChanged(c, mode);
        boolean smallOk = refreshSmallIds(c, mgr, small, smallChanged);
        if (!smallChanged || smallOk) {
            W.noteSmallUiMode(c, mode);
        }
        // 卷轴正在播时连深浅恢复也延后 1 秒补刷：force 全量帧会把
        // 动画定格成静止帧。信号不 note，补刷时再走 force 恢复。
        if (hasBig && BigProvider.inAnim() && uiModePending) {
            scheduleCatchup(c);
            return;
        }
        boolean bigOk = true;
        // 卷轴正在播的时候不要刷新，否则动画会被定格成静态帧；
        // 被跳过的这一拍 1 秒后补刷，不等下一分钟。
        if (hasBig && BigProvider.inAnim() && !force) {
            scheduleCatchup(c);
            bigOk = false;
        }
        if (hasBig && (!BigProvider.inAnim() || force)) {
            for (int id : big) {
                try {
                    boolean done = false;
                    if (!fullFrame) {
                        // 文本没变就不发 partial 帧：部分启动器收到
                        // partiallyUpdateAppWidget 也重建视图，动画布局
                        // 一重建就重播切页动画。行倒计时靠下面 notify。
                        String fp = BigProvider.partialFingerprint(c, id);
                        String lastFp = W.prefs(c).getString("widget_partial_fp_" + id, "");
                        if (fp.equals(lastFp)) {
                            done = true;
                        }
                    }
                    if (!fullFrame && !done) {
                        // 平时走 partial：不重建视图树，列表滚动位置保持不变；
                        // 行内倒计时靠 notifyLists 每分钟更新。
                        // 指纹在帧下发后才写，失败不写、下一分钟重试。
                        android.widget.RemoteViews pv = BigProvider.buildPartial(c, id);
                        if (pv != null) {
                            try {
                                mgr.partiallyUpdateAppWidget(id, pv);
                                W.prefs(c).edit().putString("widget_partial_fp_" + id,
                                        BigProvider.partialFingerprint(c, id)).commit();
                                done = true;
                            } catch (Throwable ignored) {
                            }
                        }
                    }
                    if (!done) {
                        android.widget.RemoteViews v = BigProvider.build(c, id);
                        if (v == null) {
                            bigOk = false;
                        } else {
                            mgr.updateAppWidget(id, v);
                            BigProvider.markDelivered(c, id,
                                    BigProvider.layoutNameFor(c, false));
                        }
                    }
                    if (force) {
                        // 主题切换后两页都要重拉；只 notify 当前页会让另一页空着
                        BigProvider.notifyBoth(c, mgr, id);
                    } else {
                        BigProvider.notifyLists(c, mgr, id);
                    }
                } catch (Throwable t) {
                    // 单张失败不挡其余卡；信号不 note，下一分钟再 force。
                    bigOk = false;
                }
            }
        }
        // 无待处理信号时 note 只是写基线，随时可写；有信号则必须
        // 大小卡全部交付成功才记，否则下一分钟心跳继续 force 恢复。
        if (!uiModePending || (smallOk && bigOk)) {
            W.noteUiMode(c, mode);
        }
    }

    private static PendingIntent pending(Context c) {
        Intent intent = new Intent(c, TickReceiver.class);
        intent.setAction(ACTION);
        return PendingIntent.getBroadcast(c, RC, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
