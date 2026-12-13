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
 * anim 布局下只下发 partial 播放帧（整块左/右滑 420ms），不重建视图、
 * 不 notify 列表，切页前后滚动位置不变；still 布局首次切页走全量帧。
 * 没有延迟补帧，所以一按只播一次、连点天然打断最后一次为准。
 */
public class ModeReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context c, Intent intent) {
        // 先翻篇再翻页：0 点刚过切页时 rollover 会清 widget_view_*，
        // 若先写目标页再被 refreshSmall 里的 rollover 清掉，页就白切了
        try {
            W.rollover(c);
        } catch (Throwable ignored) {
        }
        int widgetId = intent == null ? AppWidgetManager.INVALID_APPWIDGET_ID
                : intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,
                        AppWidgetManager.INVALID_APPWIDGET_ID);
        // 目标栏只翻转一次；用 commit 保证紧接着 build() 读到的就是新值。
        // 带 widgetId 时只翻这一张卡（per-widget 键），没带保持旧行为翻全部。
        final boolean target;
        if (widgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
            target = !W.tomorrowView(c, widgetId);
            W.prefs(c).edit()
                    .putString("widget_view_" + widgetId, target ? "tomorrow" : "today")
                    .commit();
        } else {
            target = !W.tomorrowView(c);
            W.prefs(c).edit().putString("widget_view", target ? "tomorrow" : "today").commit();
        }

        // 动画窗口内的心跳整卡刷新会让路，别把卷轴定格成静态帧
        BigProvider.markAnim();

        // 小卡是另一张 widget，跟大卡无关，照旧刷新
        Tick.refreshSmall(c);

        AppWidgetManager mgr = AppWidgetManager.getInstance(c);
        int[] big = widgetId != AppWidgetManager.INVALID_APPWIDGET_ID
                ? new int[]{widgetId}
                : mgr.getAppWidgetIds(new ComponentName(c, BigProvider.class));
        if (big == null || big.length == 0) {
            return;
        }

        for (int id : big) {
            boolean done = false;
            if (BigProvider.isAnimLayout(c, id)) {
                // 已是 anim 布局：partial 只发播放帧，不重建视图、不 notify，
                // 两页列表滚动位置保持不变（数据没变，notify 只会重置滚动）。
                RemoteViews pv = BigProvider.buildPlayPartial(c, id);
                if (pv != null) {
                    try {
                        mgr.partiallyUpdateAppWidget(id, pv);
                        done = true;
                    } catch (Throwable ignored) {
                    }
                }
            }
            if (done) {
                // 切页帧已下发，同步心跳指纹，避免下一分钟再发 partial 帧
                W.prefs(c).edit().putString("widget_partial_fp_" + id,
                        BigProvider.partialFingerprint(c, id)).commit();
                // 切入页数据版本变了才 notify 刷旧列表，版本没变不碰滚动
                BigProvider.notifyPageIfVersionChanged(c, mgr, id, target);
            }
            if (!done) {
                // still 布局（刚添加/同步后首次切页）或 partial 失败：
                // 全量播放帧，这一次重建不可避免，之后切页都走 partial。
                RemoteViews v = BigProvider.build(c, id, true);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                    BigProvider.markDelivered(c, id,
                            BigProvider.layoutNameFor(c, true));
                    BigProvider.notifyLists(c, mgr, id);
                }
            }
        }
    }
}
