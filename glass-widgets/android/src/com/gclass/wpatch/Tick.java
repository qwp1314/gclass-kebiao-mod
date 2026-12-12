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
    static final String ACTION_PLAY = "com.arousx.gdbtu_kebiao.WIDGET_PLAY";
    private static final int RC = 300;
    private static final int RC_PLAY = 301;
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

    /** 预置帧之后约 120ms 再播动画，保证滑出页已经真正画在屏上 */
    static void play(Context c) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am == null) {
            return;
        }
        // 卷轴动画 420ms，等它播完再覆盖静态帧，中途覆盖会把动画掐断
        long at = System.currentTimeMillis() + 470L;
        try {
            if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) {
                am.set(AlarmManager.RTC_WAKEUP, at, playPending(c));
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, playPending(c));
            }
        } catch (Throwable t) {
            try {
                am.set(AlarmManager.RTC_WAKEUP, at, playPending(c));
            } catch (Throwable ignored) {
            }
        }
    }

    /** 只补大卡的静态帧（轻量帧，不重绑列表），避免动画播完还留着带滑动的指令 */
    static void playRefresh(Context c) {
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if (big != null) {
            for (int id : big) {
                android.widget.RemoteViews v = BigProvider.buildStill(c, id);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                    BigProvider.notifyLists(c, mgr, id);
                }
            }
        }
    }


    /** 只刷小卡（大卡的切页帧是轻量帧，不走整卡重建） */
    static void refreshSmall(Context c) {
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
        schedule(c);
    }

    static void refreshAll(Context c) {
        W.rollover(c);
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
        // 卷轴正在播的时候不要整卡刷新，否则动画会被定格成静态帧。
        if (big != null && !BigProvider.inAnim()) {
            for (int id : big) {
                android.widget.RemoteViews v = BigProvider.build(c, id);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                    // 整卡重建不等于列表重绑：不 notify 的话工厂缓存旧 rows，
                    // 行内倒计时和跨天数据会停在旧值。
                    BigProvider.notifyLists(c, mgr, id);
                }
            }
        }
        schedule(c);
    }

    private static PendingIntent playPending(Context c) {
        Intent intent = new Intent(c, TickReceiver.class);
        intent.setAction(ACTION_PLAY);
        return PendingIntent.getBroadcast(c, RC_PLAY, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static PendingIntent pending(Context c) {
        Intent intent = new Intent(c, TickReceiver.class);
        intent.setAction(ACTION);
        return PendingIntent.getBroadcast(c, RC, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
