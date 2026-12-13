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
    private static final int RC = 300;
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
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] small = mgr.getAppWidgetIds(new ComponentName(c, SmallProvider.class));
        if (small != null) {
            for (int id : small) {
                android.widget.RemoteViews v = SmallProvider.build(c);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                }
            }
        }
    }

    static void refreshAll(Context c) {
        try {
            refreshAllInner(c);
        } finally {
            schedule(c);
        }
    }

    private static void refreshAllInner(Context c) {
        String dateBefore = W.prefs(c).getString("widget_list_date", "");
        W.rollover(c);
        // 翻篇那一分钟走全量静止帧：视图已重置回今日页，
        // partial 帧不碰 flipper，压不住昨晚停在明日页的画面。
        boolean rolledOver = !W.prefs(c).getString("widget_list_date", "")
                .equals(dateBefore == null ? "" : dateBefore);
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] small = mgr.getAppWidgetIds(new ComponentName(c, SmallProvider.class));
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if (small != null) {
            for (int id : small) {
                android.widget.RemoteViews v = SmallProvider.build(c);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                }
            }
        }
        // 卷轴正在播的时候不要刷新，否则动画会被定格成静态帧。
        if (big != null && !BigProvider.inAnim()) {
            for (int id : big) {
                boolean done = false;
                if (!rolledOver) {
                    // 文本没变就不发 partial 帧：部分启动器收到
                    // partiallyUpdateAppWidget 也重建视图，动画布局
                    // 一重建就重播切页动画。行倒计时靠下面 notify。
                    String fp = BigProvider.partialFingerprint(c, id);
                    String lastFp = W.prefs(c).getString("widget_partial_fp_" + id, "");
                    if (fp.equals(lastFp)) {
                        done = true;
                    } else {
                        W.prefs(c).edit().putString("widget_partial_fp_" + id, fp).commit();
                    }
                }
                if (!rolledOver && !done) {
                    // 平时走 partial：不重建视图树，列表滚动位置保持不变；
                    // 行内倒计时靠 notifyLists 每分钟更新。
                    android.widget.RemoteViews pv = BigProvider.buildPartial(c, id);
                    if (pv != null) {
                        try {
                            mgr.partiallyUpdateAppWidget(id, pv);
                            done = true;
                        } catch (Throwable ignored) {
                        }
                    }
                }
                if (!done) {
                    android.widget.RemoteViews v = BigProvider.build(c, id);
                    if (v != null) {
                        mgr.updateAppWidget(id, v);
                    }
                }
                BigProvider.notifyLists(c, mgr, id);
            }
        }
    }

    private static PendingIntent pending(Context c) {
        Intent intent = new Intent(c, TickReceiver.class);
        intent.setAction(ACTION);
        return PendingIntent.getBroadcast(c, RC, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
