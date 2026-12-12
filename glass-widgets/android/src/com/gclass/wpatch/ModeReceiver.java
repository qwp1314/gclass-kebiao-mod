package com.gclass.wpatch;

import android.appwidget.AppWidgetManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

/**
 * 大卡右上角「明日 / 今日」切换。
 *
 * 一次点击只下发一帧完整整卡：下层停在旧页，上层把新页带着整卡底面从右侧推入。
 * 没有延迟补帧，所以一按只播一次、连点天然打断最后一次为准。
 */
public class ModeReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context c, Intent intent) {
        // 目标栏只翻转一次；用 commit 保证紧接着 build() 读到的就是新值
        final boolean target = !W.tomorrowView(c);
        W.prefs(c).edit().putString("widget_view", target ? "tomorrow" : "today").commit();

        // 动画窗口内的心跳整卡刷新会让路，别把卷轴定格成静态帧
        BigProvider.markAnim();

        // 小卡是另一张 widget，跟大卡无关，照旧刷新
        Tick.refreshSmall(c);

        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] big = mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if (big == null || big.length == 0) {
            return;
        }

        for (int id : big) {
            RemoteViews v = BigProvider.build(c, id, true);
            if (v != null) {
                mgr.updateAppWidget(id, v);
                BigProvider.notifyLists(c, mgr, id);
            }
        }
    }
}
