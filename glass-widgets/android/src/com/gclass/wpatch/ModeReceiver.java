package com.gclass.wpatch;

import android.appwidget.AppWidgetManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import android.widget.RemoteViews;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * 大卡右上角「明日 / 今日」切换。
 *
 * anim 布局下只下发 partial 播放帧（整块左/右滑 420ms），不重建视图、
 * 不 notify 列表，切页前后滚动位置不变。
 *
 * still 布局（刚添加/同步/onUpdate/翻篇后的全量静止帧）首点走两步帧：
 * 先全量下发 anim 布局但停在旧页，再延迟约 100ms 下发 partial 播放帧。
 * 若直接全量播放帧，flipper 以目标页创建且 animateFirstView=false，
 * 久不使用后第一下就无动画直接切换。连点用代次计数丢弃过期延迟帧，
 * 第二下已是 anim 布局走 partial，最后一次为准。
 */
public class ModeReceiver extends BroadcastReceiver {

    /** 切页代次：每次点按 +1，延迟帧只认自己那一代 */
    private static final AtomicInteger sGen = new AtomicInteger();

    @Override
    public void onReceive(Context c, Intent intent) {
        final int gen = sGen.incrementAndGet();
        // 先翻篇再翻页：0 点刚过切页时 rollover 会清 widget_view_*，
        // 若先写目标页再被 refreshSmall 里的 rollover 清掉，页就白切了
        try {
            W.rollover(c);
        } catch (Throwable ignored) {
        }
        int widgetId = intent == null ? AppWidgetManager.INVALID_APPWIDGET_ID
                : intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,
                        AppWidgetManager.INVALID_APPWIDGET_ID);
        // 目标栏只翻转一次；用 commit 保证紧接着 build() 读到的就是新值，
        // 连点时第二下也能读到目标页再翻回来。带 widgetId 时只翻这一张卡
        // （per-widget 键），没带保持旧行为翻全部。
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

        final List<Integer> twoStep = new ArrayList<>();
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
                continue;
            }
            if (!BigProvider.isAnimLayout(c, id)) {
                // still 布局首点：第一帧 anim 布局停在旧页（藏着摆页号不播），
                // 记账 anim 并 notify 让两页列表先有数据，延迟帧再滑动切页。
                RemoteViews v = BigProvider.buildAnimStillAt(c, id, !target);
                if (v != null) {
                    try {
                        mgr.updateAppWidget(id, v);
                        BigProvider.markDelivered(c, id, BigProvider.LAYOUT_ANIM);
                        BigProvider.notifyLists(c, mgr, id);
                        twoStep.add(id);
                        continue;
                    } catch (Throwable ignored) {
                    }
                }
            }
            // partial 失败或第一帧下发失败：全量播放帧兜底，
            // 页至少切对，之后切页都走 partial。
            RemoteViews v = BigProvider.build(c, id, true);
            if (v != null) {
                mgr.updateAppWidget(id, v);
                BigProvider.markDelivered(c, id,
                        BigProvider.layoutNameFor(c, true));
                BigProvider.notifyLists(c, mgr, id);
            }
        }

        if (twoStep.isEmpty()) {
            return;
        }
        // goAsync 保进程活到延迟帧下发；100ms 足够启动器完成第一帧重建，
        // 又不让点按显得迟钝。动画窗口 760ms 覆盖延迟+420ms 滑动。
        final PendingResult pending = goAsync();
        final Context app = c.getApplicationContext();
        new Handler(Looper.getMainLooper()).postDelayed(() -> {
            try {
                // 期间又点了：过期延迟帧丢弃，新一代已按最新目标页处理
                if (gen != sGen.get()) {
                    return;
                }
                AppWidgetManager m = AppWidgetManager.getInstance(app);
                for (int id : twoStep) {
                    boolean done = false;
                    RemoteViews pv = BigProvider.buildPlayPartial(app, id);
                    if (pv != null) {
                        try {
                            m.partiallyUpdateAppWidget(id, pv);
                            done = true;
                        } catch (Throwable ignored) {
                        }
                    }
                    if (done) {
                        W.prefs(app).edit().putString("widget_partial_fp_" + id,
                                BigProvider.partialFingerprint(app, id)).commit();
                        BigProvider.notifyPageIfVersionChanged(app, m, id, target);
                    } else {
                        // partial 失败回退全量播放帧，页切对优先于动画
                        RemoteViews v = BigProvider.build(app, id, true);
                        if (v != null) {
                            m.updateAppWidget(id, v);
                            BigProvider.markDelivered(app, id,
                                    BigProvider.layoutNameFor(app, true));
                            BigProvider.notifyLists(app, m, id);
                        }
                    }
                }
            } finally {
                pending.finish();
            }
        }, 100L);
    }
}
