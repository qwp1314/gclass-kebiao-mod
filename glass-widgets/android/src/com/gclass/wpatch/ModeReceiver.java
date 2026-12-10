package com.gclass.wpatch;

import android.appwidget.AppWidgetManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;

/** 大卡右上角「明日 / 今日」切换 */
public class ModeReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        boolean tomorrow = W.tomorrowView(c);
        W.prefs(c).edit()
                .putString("widget_view", tomorrow ? "today" : "tomorrow")
                .putInt("widget_view_seq", W.prefs(c).getInt("widget_view_seq", 0) + 1)
                .commit();
        // 小卡跟着换内容；大卡这一下只发轻量帧（切页 + 按钮文字），
        // 不重绑列表适配器，避免切页时列表自己挪半行再回位。
        Tick.refreshSmall(c);
        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if (big != null) {
            for (int id : big) {
                android.widget.RemoteViews v = BigProvider.buildSwap(c, !tomorrow);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                }
            }
        }

        // 点按那一帧带滑动指令，必须在动画播完后补一帧静态帧，
        // 否则桌面会一直缓存「带指令」的那份，回桌面就重播（大卡和按钮都会）。
        // 这里不能只靠闹钟：系统常把精确闹钟降级成不精确，迟迟不到就等于没补。
        // 用 goAsync 逮住广播的生命周期，自己等动画播完再补一帧。
        final PendingResult pr = goAsync();
        final Context app = c.getApplicationContext();
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    Thread.sleep(520L);
                } catch (InterruptedException ignored) {
                }
                try {
                    Tick.playRefresh(app);
                } catch (Throwable ignored) {
                }
                try {
                    pr.finish();
                } catch (Throwable ignored) {
                }
            }
        }).start();
    }
}
