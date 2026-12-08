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

    static void refreshAll(Context c) {
        W.rollover(c);
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] small = mgr.getAppWidgetIds(new ComponentName(c, SmallProvider.class));
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        int listId = W.id(c, "widget_list");
        int listIdT = W.id(c, "widget_list_t");
        int listIdTr = W.id(c, "widget_list_tr");
        int listIdR = W.id(c, "widget_list_r");
        if (small != null) {
            for (int id : small) {
                android.widget.RemoteViews v = SmallProvider.build(c);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                }
            }
        }
        if (big != null) {
            for (int id : big) {
                android.widget.RemoteViews v = BigProvider.build(c, id);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                }
                if (listId != 0) {
                    mgr.notifyAppWidgetViewDataChanged(id, listId);
                }
                if (listIdT != 0) {
                    mgr.notifyAppWidgetViewDataChanged(id, listIdT);
                }
                if (listIdTr != 0) {
                    mgr.notifyAppWidgetViewDataChanged(id, listIdTr);
                }
                if (listIdR != 0) {
                    mgr.notifyAppWidgetViewDataChanged(id, listIdR);
                }
            }
        }
        schedule(c);
    }

    private static PendingIntent pending(Context c) {
        Intent intent = new Intent(c, TickReceiver.class);
        intent.setAction(ACTION);
        return PendingIntent.getBroadcast(c, RC, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
