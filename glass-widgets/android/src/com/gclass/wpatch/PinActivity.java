package com.gclass.wpatch;

import android.app.Activity;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.widget.Toast;

/** 一键添加桌面小组件：系统弹授权框，先小卡后大卡 */
public class PinActivity extends Activity {

    public static final String ACTION_NEXT = "com.arousx.gdbtu_kebiao.PIN_NEXT";
    private static final int RC_NEXT = 710;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        try {
            if (Build.VERSION.SDK_INT < 26) {
                Toast.makeText(this, "系统版本不支持一键添加，请长按桌面手动添加组件", Toast.LENGTH_LONG).show();
                finish();
                return;
            }
            AppWidgetManager mgr = AppWidgetManager.getInstance(this);
            if (!mgr.isRequestPinAppWidgetSupported()) {
                Toast.makeText(this, "当前桌面不支持一键添加，请长按桌面手动添加组件", Toast.LENGTH_LONG).show();
                finish();
                return;
            }
            ComponentName small = new ComponentName(this, SmallProvider.class);
            Intent next = new Intent(this, PinReceiver.class);
            next.setAction(ACTION_NEXT);
            PendingIntent cb = PendingIntent.getBroadcast(this, RC_NEXT, next,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            mgr.requestPinAppWidget(small, null, cb);
        } catch (Throwable t) {
            Toast.makeText(this, "一键添加失败，请在桌面长按手动添加", Toast.LENGTH_LONG).show();
        }
        finish();
    }
}
