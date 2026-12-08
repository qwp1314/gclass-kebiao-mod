package com.gclass.wpatch;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

/** 小卡固定成功后，接着请求大卡 */
public class PinReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        try {
            if (Build.VERSION.SDK_INT < 26) {
                return;
            }
            AppWidgetManager mgr = AppWidgetManager.getInstance(c);
            if (!mgr.isRequestPinAppWidgetSupported()) {
                return;
            }
            ComponentName big = new ComponentName(c, BigProvider.class);
            mgr.requestPinAppWidget(big, null, (PendingIntent) null);
            Tick.refreshAll(c);
        } catch (Throwable ignored) {
        }
    }
}
