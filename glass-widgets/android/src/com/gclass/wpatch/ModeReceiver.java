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
        final boolean tomorrow = W.tomorrowView(c);
        // 只改「当前看哪一栏」这一个标记，不碰 widget_view_seq（那个会触发整卡重建）。
        W.prefs(c).edit()
                .putString("widget_view", tomorrow ? "today" : "tomorrow")
                .commit();

        // 小卡是另一张 widget，跟大卡无关，照旧刷新。
        Tick.refreshSmall(c);

        final AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if (big == null || big.length == 0) {
            return;
        }

        // 第一帧：起卷轴。局部增量更新，不重绑适配器、不整卡替换，
        // 列表还在原树上，滚动位置不会归零。
        for (int id : big) {
            android.widget.RemoteViews v = BigProvider.buildSwitchStart(c, !tomorrow);
            if (v != null) {
                applyPartial(mgr, id, v);
            }
        }

        // 420ms 卷轴播完后再补一帧静态帧（收起翻页器、露出带列表的静态页）。
        // 不能只靠闹钟：系统常把精确闹钟降级成不精确，迟迟不到就等于没补。
        final PendingResult pr = goAsync();
        final Context app = c.getApplicationContext();
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    Thread.sleep(470L);
                } catch (InterruptedException ignored) {
                }
                try {
                    AppWidgetManager m2 = AppWidgetManager.getInstance(app);
                    int[] ids = m2.getAppWidgetIds(new ComponentName(app, BigProvider.class));
                    if (ids != null) {
                        for (int id : ids) {
                            android.widget.RemoteViews v =
                                    BigProvider.buildPartial(app, !tomorrow);
                            if (v != null) {
                                applyPartial(m2, id, v);
                            }
                        }
                    }
                } catch (Throwable ignored) {
                }
                try {
                    pr.finish();
                } catch (Throwable ignored) {
                }
            }
        }).start();
    }

    /**
     * 优先走局部增量更新：宿主把指令直接打在已经膨胀好的视图树上，
     * 集合视图（ListView）不重建，用户滑到的位置能保住。
     * 个别桌面不支持增量更新时退回整卡更新（这一下滚动位置会丢）。
     */
    private static void applyPartial(AppWidgetManager mgr, int widgetId,
            android.widget.RemoteViews v) {
        try {
            mgr.partiallyUpdateAppWidget(widgetId, v);
        } catch (Throwable t) {
            try {
                mgr.updateAppWidget(widgetId, v);
            } catch (Throwable ignored) {
            }
        }
    }
}
