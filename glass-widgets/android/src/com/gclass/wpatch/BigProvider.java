package com.gclass.wpatch;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.widget.RemoteViews;

/**
 * 4×2「今日课表」大卡：
 * 今日、明日各占一个 ViewFlipper，每页只有一份列表（另一格是透明空页）。
 * 切明日：今日页左出、明日页右入；切回：明日页右出、今日页左入。
 * 每页单份列表，切页前后是同一个 ListView，滚动位置不会跳回顶部。
 */
public class BigProvider extends AppWidgetProvider {

    public static final String ACTION_TOGGLE = "com.arousx.gdbtu_kebiao.TOGGLE_LIST_MODE";

    @Override
    public void onUpdate(Context c, AppWidgetManager mgr, int[] ids) {
        int mode = W.uiMode(c);
        boolean uiModePending = false;
        try {
            W.rollover(c);
            // 只 peek 不 note：onUpdate 可能只带新加的那张卡，
            // 在这里记掉全局信号会让桌面上原有大卡的隐藏页
            // 再等不到心跳 force 恢复。
            uiModePending = W.uiModeChanged(c, mode);
        } catch (Throwable ignored) {
        }
        boolean allOk = true;
        for (int id : ids) {
            try {
                // 切页动画窗口内不发全量静止帧掐断动画（深浅恢复也一样，
                // 延后到 1 秒补刷）：数据由补刷和下一分钟心跳补上。
                if (inAnim()) {
                    Tick.scheduleCatchup(c);
                    allOk = false;
                    continue;
                }
                RemoteViews v = build(c, id);
                if (v == null) {
                    allOk = false;
                } else {
                    mgr.updateAppWidget(id, v);
                    markDelivered(c, id, layoutNameFor(c, false));
                }
                if (uiModePending) {
                    notifyBoth(c, mgr, id);
                } else {
                    notifyLists(c, mgr, id);
                }
            } catch (Throwable ignored) {
                allOk = false;
            }
        }
        // 只有这次 ids 覆盖全部大卡且全部交付成功，才记全局信号；
        // 子集/失败留给心跳 force 恢复其余卡。无信号时写基线无妨。
        try {
            if (!uiModePending) {
                W.noteUiMode(c, mode);
            } else if (allOk && coversAllBig(c, mgr, ids)) {
                W.noteUiMode(c, mode);
            }
        } catch (Throwable ignored) {
        }
        Tick.schedule(c);
    }

    private static boolean coversAllBig(Context c, AppWidgetManager mgr,
            int[] ids) {
        int[] all = mgr.getAppWidgetIds(
                new android.content.ComponentName(c, BigProvider.class));
        if (all == null || all.length == 0) {
            return true;
        }
        for (int id : all) {
            boolean found = false;
            for (int given : ids) {
                if (given == id) {
                    found = true;
                    break;
                }
            }
            if (!found) {
                return false;
            }
        }
        return true;
    }

    @Override
    public void onEnabled(Context c) {
        Tick.schedule(c);
    }

    @Override
    public void onDisabled(Context c) {
        Tick.schedule(c);
    }

    /**
     * 用户拉伸 / 缩放后 launcher 会回调这里（华为拖动时可能连续多次）。
     * 列表固定三行高，缩放不需要重建整卡：只 notify 两页列表，
     * 避免反复重建丢滚动、布局被切回 still、列表暂时空白。
     */
    @Override
    public void onAppWidgetOptionsChanged(Context c, AppWidgetManager mgr,
            int widgetId, android.os.Bundle newOptions) {
        try {
            notifyBoth(c, mgr, widgetId);
        } catch (Throwable ignored) {
        }
        super.onAppWidgetOptionsChanged(c, mgr, widgetId, newOptions);
    }

    @Override
    public void onDeleted(Context c, int[] ids) {
        // 清掉这张卡自己的视图状态和旧版尺寸键，别留垃圾键
        android.content.SharedPreferences.Editor ed = W.prefs(c).edit();
        for (int id : ids) {
            ed.remove("widget_view_" + id);
            ed.remove("widget_layout_" + id);
            ed.remove("widget_partial_fp_" + id);
            ed.remove("widget_notify_ver_" + id + "_today");
            ed.remove("widget_notify_ver_" + id + "_tomorrow");
            ed.remove("widget_min_height_" + id);
            ed.remove("widget_max_height_" + id);
            ed.remove("widget_min_width_" + id);
        }
        ed.apply(); // 删除清理不需要同步读，apply 即可
        super.onDeleted(c, ids);
    }

    /**
     * 当前页每分钟 notify 更新行倒计时（保留通道，华为是否因此重建待真机确认）；
     * 隐藏页只在数据版本与上次 notify 该页时不同才 notify，
     * 否则改课后切过去会看到旧列表，频繁 notify 又会重置滚动。
     */
    static void notifyLists(Context c, AppWidgetManager mgr, int widgetId) {
        boolean tomorrow = W.tomorrowView(c, widgetId);
        notifyPage(c, mgr, widgetId, tomorrow);
        notifyPageIfVersionChanged(c, mgr, widgetId, !tomorrow);
    }

    /** 两页都无条件 notify（缩放后恢复列表用），并记录已 notify 版本 */
    static void notifyBoth(Context c, AppWidgetManager mgr, int widgetId) {
        notifyPage(c, mgr, widgetId, false);
        notifyPage(c, mgr, widgetId, true);
    }

    private static void notifyPage(Context c, AppWidgetManager mgr, int widgetId,
            boolean tomorrowPage) {
        int listId = W.id(c, tomorrowPage ? "widget_list_m2" : "widget_list_m1");
        if (listId != 0) {
            mgr.notifyAppWidgetViewDataChanged(widgetId, listId);
            W.prefs(c).edit().putString(notifyVerKey(widgetId, tomorrowPage),
                    dataVer(c)).apply();
        }
    }

    /** 数据版本没变就不 notify，避免切页时重置该页滚动位置 */
    static void notifyPageIfVersionChanged(Context c, AppWidgetManager mgr, int widgetId,
            boolean tomorrowPage) {
        String last = W.prefs(c).getString(notifyVerKey(widgetId, tomorrowPage), "");
        if (!dataVer(c).equals(last)) {
            notifyPage(c, mgr, widgetId, tomorrowPage);
        }
    }

    private static String notifyVerKey(int widgetId, boolean tomorrowPage) {
        return "widget_notify_ver_" + widgetId + (tomorrowPage ? "_tomorrow" : "_today");
    }

    private static String dataVer(Context c) {
        String ver = W.prefs(c).getString("widget_data_ver", "0");
        return ver == null ? "0" : ver;
    }

    static RemoteViews build(Context c, int widgetId) {
        return build(c, widgetId, false);
    }

    static RemoteViews build(Context c, int widgetId, boolean playPass) {
        try {
            return buildInner(c, widgetId, playPass, false, null, false);
        } catch (Throwable t) {
            return fault(c, t);
        }
    }

    /**
     * 两步切页的第一帧：anim 布局全量重建，但藏着摆回旧页、不播动画。
     * still 布局首点若直接全量播放帧，flipper 以目标页创建且
     * animateFirstView=false，第一下就无动画直接切换；先用这一帧把
     * anim 布局停在旧页，短延迟后再 partial 播放帧才有滑动。
     */
    static RemoteViews buildAnimStillAt(Context c, int widgetId, boolean oldTomorrow) {
        try {
            return buildInner(c, widgetId, false, false, oldTomorrow, true);
        } catch (Throwable t) {
            return fault(c, t);
        }
    }

    /** 出异常时别让桌面留空白：把异常直接画到卡上，方便定位 */
    static RemoteViews fault(Context c, Throwable t) {
        // 静止帧用无动画布局：每分钟心跳整卡刷新时，启动器可能重建
        // 视图树或重放 setDisplayedChild，带 in/outAnimation 的布局
        // 就会每分钟把切页动画重播一次。无动画布局从根上杜绝，
        // 只有点按那一帧用带动画的布局。
        int layout = W.layoutId(c, "widget_today_list_still");
        if (layout == 0) {
            layout = W.layoutId(c, "widget_today_list");
        }
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        String msg = t.getClass().getSimpleName() + ": " + t.getMessage();
        // 布局里只有带后缀的 id（_m1 今日 / _m2 明日），无后缀的查不到，
        // 异常信息必须写到默认可见的 _m1 页上才看得见。
        int h = W.id(c, "tv_list_header_m1");
        if (h != 0) {
            v.setTextViewText(h, "组件异常");
        }
        int block = W.id(c, "tv_list_empty_block_m1");
        int line = W.id(c, "tv_list_empty_m1");
        int sub = W.id(c, "tv_list_empty_sub_m1");
        if (block != 0) {
            v.setViewVisibility(block, 0);
        }
        if (line != 0) {
            v.setTextViewText(line, msg);
        }
        if (sub != 0) {
            v.setTextViewText(sub, "截图发我");
        }
        // 摆好页号：今日页可见、明日停透明空页，否则重建后两页叠显，
        // 明日页在布局顺序靠后会盖住异常信息。列表全隐藏，按钮摆今日。
        stillFlip(v, c, false);
        stillButton(v, c, false);
        labelButton(v, c);
        int list1 = W.id(c, "widget_list_m1");
        if (list1 != 0) {
            v.setViewVisibility(list1, 8);
        }
        int list2 = W.id(c, "widget_list_m2");
        if (list2 != 0) {
            v.setViewVisibility(list2, 8);
        }
        int block2 = W.id(c, "tv_list_empty_block_m2");
        if (block2 != 0) {
            v.setViewVisibility(block2, 8);
        }
        return v;
    }


    private static final String FLIP_M = "widget_flip_m";
    private static final String FLIP_T = "widget_flip_t";

    static final String LAYOUT_ANIM = "widget_today_list";
    static final String LAYOUT_STILL = "widget_today_list_still";

    /** 当前桌面上这张卡实际显示的布局名（全量构建时写入），partial 更新靠它对齐 */
    static String currentLayoutName(Context c, int widgetId) {
        String name = W.prefs(c).getString("widget_layout_" + widgetId, LAYOUT_STILL);
        return LAYOUT_ANIM.equals(name) ? LAYOUT_ANIM : LAYOUT_STILL;
    }

    static boolean isAnimLayout(Context c, int widgetId) {
        return LAYOUT_ANIM.equals(currentLayoutName(c, widgetId));
    }

    /** 全量帧实际会用的布局名（still 缺失时回退 anim，与 buildInner 一致） */
    static String layoutNameFor(Context c, boolean playPass) {
        String name = playPass ? LAYOUT_ANIM : LAYOUT_STILL;
        if (W.layoutId(c, name) == 0) {
            name = LAYOUT_ANIM;
        }
        return name;
    }

    /**
     * 帧真正下发后才记账布局与心跳指纹。乐观记账时华为丢帧会让
     * prefs 记录与桌面实际显示不一致，后续 partial 用错布局重建叠显。
     */
    static void markDelivered(Context c, int widgetId, String layoutName) {
        W.prefs(c).edit().putString("widget_layout_" + widgetId, layoutName).commit();
        W.prefs(c).edit().putString("widget_partial_fp_" + widgetId,
                partialFingerprint(c, widgetId)).commit();
    }

    /**
     * 动画窗口：这 760ms 内的整卡刷新全部跳过。
     * 分钟心跳、同步回来的数据都可能正好砸在卷轴播到一半的时候，
     * 那样会把动画直接定格成静态帧。
     */
    private static volatile long sAnimUntil = 0L;

    static void markAnim() {
        sAnimUntil = System.currentTimeMillis() + 760L;
    }

    static boolean inAnim() {
        return System.currentTimeMillis() < sAnimUntil;
    }

    /**
     * 点按那一帧：两个 flipper 同时走一格。
     *
     * flip_m 第 0 页是今日、第 1 页是透明空页，动画左入/左出；
     * flip_t 第 0 页是明日、第 1 页是透明空页，动画右入/右出。
     * 切明日：今日 0→1 左出，明日 1→0 右入；切回反之。
     * 两页各跑 420ms 同一条曲线，旧页滑出和新页滑入同时发生 ——
     * 这就是 App 内 PageView 的观感。每页只有一份列表，
     * 切回时还是原来那个 ListView，滚动位置保持不变。
     */
    private static void playFlip(RemoteViews v, Context c, boolean tomorrow) {
        int today = W.id(c, FLIP_M);
        int tmr = W.id(c, FLIP_T);
        if (today != 0) {
            v.setViewVisibility(today, 0);
            v.setInt(today, "setDisplayedChild", tomorrow ? 1 : 0);
        }
        if (tmr != 0) {
            v.setViewVisibility(tmr, 0);
            v.setInt(tmr, "setDisplayedChild", tomorrow ? 0 : 1);
        }
    }

    /**
     * 静止摆位：先把两个 flipper 都藏起来再摆页号，最后都显示
     * （隐藏的那页停在透明空页上，不挡画面）。
     * 可见状态下 setDisplayedChild 会把切页动画再播一遍 ——
     * 那是「过一会儿看桌面又重播动画」的来源，必须藏着摆。
     */
    private static void stillFlip(RemoteViews v, Context c, boolean tomorrow) {
        int today = W.id(c, FLIP_M);
        int tmr = W.id(c, FLIP_T);
        if (today != 0) {
            v.setViewVisibility(today, 8);
            v.setInt(today, "setDisplayedChild", tomorrow ? 1 : 0);
        }
        if (tmr != 0) {
            v.setViewVisibility(tmr, 8);
            v.setInt(tmr, "setDisplayedChild", tomorrow ? 0 : 1);
        }
        if (today != 0) {
            v.setViewVisibility(today, 0);
        }
        if (tmr != 0) {
            v.setViewVisibility(tmr, 0);
        }
    }

    /** 两页按钮各写各的栏名；收尾帧和播放帧都用它，绝不写 setDisplayedChild */
    private static void labelButton(RemoteViews v, Context c) {
        int togM = W.id(c, "widget_toggle_m");
        int togT = W.id(c, "widget_toggle_t");
        if (togM != 0) {
            v.setTextViewText(togM, "今日");
        }
        if (togT != 0) {
            v.setTextViewText(togT, "明日");
        }
    }

    /**
     * 静止摆位按钮：藏 → 设页号 → 显示。
     * 按钮是个 ViewFlipper，页号只能靠 setDisplayedChild 摆（直接改子页可见性会两页叠字），
     * 所以把这条指令压在不可见状态下发，可见之后什么都不发，缩放不会重播。
     */
    private static void stillButton(RemoteViews v, Context c, boolean tomorrow) {
        int flip = W.id(c, "widget_toggle_flip");
        if (flip != 0) {
            v.setViewVisibility(flip, 8);
            v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            v.setViewVisibility(flip, 0);
        }
    }

    private static void bindToggle(RemoteViews v, Context c, int widgetId) {
        int flip = W.id(c, "widget_toggle_flip");
        int hit = W.id(c, "widget_toggle_hit");
        int touch = hit != 0 ? hit : flip;
        if (touch != 0) {
            Intent tg = new Intent(c, ModeReceiver.class);
            tg.setAction(ACTION_TOGGLE);
            // 带上 widgetId 且用 data 区分 PendingIntent 身份，
            // 多张大卡各翻各的页，不再共用一个视图状态。
            tg.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
            tg.setData(Uri.parse("gclass://toggle/" + widgetId));
            PendingIntent tp = PendingIntent.getBroadcast(c, 10000 + widgetId, tg,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(touch, tp);
        }
    }

    /** 打开 App 的 PendingIntent，整卡根布局和课程行共用 */
    private static PendingIntent openAppPendingIntent(Context c) {
        Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (open == null) {
            return null;
        }
        open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        return PendingIntent.getActivity(c, 701, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    /**
     * 两个 flipper 各装一页：flip_m 是「今日|空页」，flip_t 是「明日|空页」。
     *
     * 静止刷新走整卡重建，藏着摆好页号再显示 ——
     * 不在可见状态下设页号就绝不播动画，所以「切完又重播」不会再出现。
     * 点按那一帧两个 flipper 同时走一格：旧页滑出、新页滑入，一按一播。
     */
    static RemoteViews buildInner(Context c, int widgetId, boolean playPass, boolean forceStill,
            Boolean pageOverride, boolean forceAnimLayout) {
        // 只有点按切页那一帧播动画；心跳/同步等静止刷新绝不播，
        // 否则过一会儿回到桌面会看到动画重播。
        boolean animate = !forceStill && playPass;

        // 静止帧用无动画布局：每分钟心跳整卡刷新时，启动器可能重建
        // 视图树或重放 setDisplayedChild，带 in/outAnimation 的布局
        // 就会每分钟把切页动画重播一次。无动画布局从根上杜绝，
        // 只有点按那一帧用带动画的布局。
        String layoutName = forceAnimLayout ? LAYOUT_ANIM : layoutNameFor(c, animate);
        int layout = W.layoutId(c, layoutName);
        if (layout == 0) {
            return null;
        }
        // 不在这里记账：调用方 updateAppWidget 成功后调 markDelivered，
        // 帧没送达时下一分钟心跳还能按旧布局自愈。
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_list_root");

        boolean tomorrow = pageOverride != null ? pageOverride : W.tomorrowView(c, widgetId);
        bindToggle(v, c, widgetId);

        // 两页各一份：今日 _m1、明日 _m2，单份列表保滚动位置
        fillPage(v, c, widgetId, false, "_m1", true);
        fillPage(v, c, widgetId, true, "_m2", true);

        labelButton(v, c);
        if (animate) {
            // 点按触发的整卡刷新：走播放帧。
            playFlip(v, c, tomorrow);
            int flip = W.id(c, "widget_toggle_flip");
            if (flip != 0) {
                v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            }
            markAnim();
        } else {
            stillButton(v, c, tomorrow);
            stillFlip(v, c, tomorrow);
        }

        if (root != 0) {
            PendingIntent pi = openAppPendingIntent(c);
            if (pi != null) {
                v.setOnClickPendingIntent(root, pi);
            }
        }
        return v;
    }


    private static void bindList(RemoteViews v, Context c, int widgetId,
            String listName, String sfx, boolean tomorrow, boolean stale) {
        int listId = W.id(c, listName);
        if (listId == 0) {
            return;
        }
        // stale 时强制收起列表只显示空态，旧日期的课程行不能挂在待刷新文案下面
        boolean empty = stale || W.rows(c, tomorrow).isEmpty();
        Intent i = new Intent(c, RowService.class);
        i.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
        String ver = W.prefs(c).getString("widget_data_ver", "0");
        i.setData(Uri.parse("gclass://rows/" + widgetId + "?v="
                + (tomorrow ? "tomorrow" : "today")
                + "&ver=" + Uri.encode(ver == null ? "0" : ver)));
        v.setRemoteAdapter(listId, i);
        // 点课程行也要能打开 App：列表会消费行点击，必须给模板
        PendingIntent pi = openAppPendingIntent(c);
        if (pi != null) {
            v.setPendingIntentTemplate(listId, pi);
        }
        // 列表和空提示在同一页里二选一：没课时把列表收起来，
        // 让空提示块（weight=1）占满这块区域
        v.setViewVisibility(listId, empty ? 8 : 0);
    }

    /** 每页都是「标题行 + 空态提示 + 固定三行高列表」：一页三节，第四节起竖直滚动 */
    private static void fillPage(RemoteViews v, Context c, int widgetId,
            boolean pageTomorrow, String sfx, boolean bindAdapter) {
        String state = W.prefs(c).getString("widget_today_state", "");
        String pageState = W.prefs(c).getString(
                pageTomorrow ? "widget_tomorrow_state" : "widget_today_state", "");
        // stale 按页判断：今日过期不该把已知无课的明日页也写成「课表待刷新」
        boolean stale = "stale".equals(pageState) || (!pageTomorrow && W.stale(c));
        java.util.List<Row> rows = W.rows(c, pageTomorrow);
        boolean empty = rows.isEmpty();

        int headerId = W.id(c, "tv_list_header" + sfx);
        if (headerId != 0) {
            // 标题不拼「· N节」，也不留「·」分隔点
            String h = W.headerFor(c, pageTomorrow);
            h = h.replace(" · ", " ").replace("·", " ").replace("  ", " ").trim();
            v.setTextViewText(headerId, h);
        }

        String line1;
        String line2 = "点我查看整周课表";
        if (stale) {
            line1 = "课表待刷新";
            line2 = "打开 App 同步一下";
        } else if (pageTomorrow) {
            line1 = "明日暂无排课";
        } else if ("done".equals(state)) {
            line1 = "今日的课都上完了";
            line2 = "好好休息 · 点我查看整周课表";
        } else {
            line1 = "今日暂无排课";
        }
        int emptyId = W.id(c, "tv_list_empty" + sfx);
        if (emptyId != 0) {
            v.setTextViewText(emptyId, line1);
        }
        int emptySubId = W.id(c, "tv_list_empty_sub" + sfx);
        if (emptySubId != 0) {
            v.setTextViewText(emptySubId, line2);
        }
        int blockId = W.id(c, "tv_list_empty_block" + sfx);
        if (blockId != 0) {
            // stale 即使 rows 非空也显示空态；done 且 rows 非空则显示列表（已下课行）
            v.setViewVisibility(blockId, (empty || stale) ? 0 : 8);
        }
        if (bindAdapter) {
            bindList(v, c, widgetId, "widget_list" + sfx, sfx, pageTomorrow, stale);
        } else {
            // partial 帧不重绑 adapter（重绑会重置滚动），只同步列表可见性，
            // stale/无课时收起列表的逻辑与全量帧一致。
            int listId = W.id(c, "widget_list" + sfx);
            if (listId != 0) {
                v.setViewVisibility(listId, (empty || stale) ? 8 : 0);
            }
        }
    }

    /**
     * 分钟心跳的 partial 帧：用当前已显示的布局，只更新两页文本与空态可见性，
     * 不碰 flipper/button 页号、不重绑列表——视图树不重建，滚动位置保持不变。
     * 失败返回 null，调用方回退全量 build。
     */
    /**
     * partial 帧内容指纹：标题/状态/空态这些文本没变时，心跳不发
     * RemoteViews，只 notify 列表更新行内倒计时。部分启动器对
     * partiallyUpdateAppWidget 也会重建视图树，带动画布局一重建
     * 就把切页动画重播一次——不发帧就没得重播。
     */
    static String partialFingerprint(Context c, int widgetId) {
        android.content.SharedPreferences p = W.prefs(c);
        return currentLayoutName(c, widgetId)
                + "|" + W.tomorrowView(c, widgetId)
                + "|" + p.getString("widget_mode", "")
                + "|" + p.getString("widget_header", "")
                + "|" + p.getString("widget_header_tomorrow", "")
                + "|" + p.getString("widget_today_state", "")
                + "|" + p.getString("widget_tomorrow_state", "")
                + "|" + W.rows(c, false).isEmpty()
                + "|" + W.rows(c, true).isEmpty()
                + "|" + W.stale(c);
    }

    static RemoteViews buildPartial(Context c, int widgetId) {
        try {
            int layout = W.layoutId(c, currentLayoutName(c, widgetId));
            if (layout == 0) {
                return null;
            }
            RemoteViews v = new RemoteViews(c.getPackageName(), layout);
            fillPage(v, c, widgetId, false, "_m1", false);
            fillPage(v, c, widgetId, true, "_m2", false);
            labelButton(v, c);
            return v;
        } catch (Throwable t) {
            return null;
        }
    }

    /**
     * 切页的 partial 播放帧（当前已是 anim 布局时用）：只发 playFlip +
     * 按钮页号，不重建视图、不 notify 列表，两页滚动位置都保持不变。
     * 失败返回 null，调用方回退全量播放帧。
     */
    static RemoteViews buildPlayPartial(Context c, int widgetId) {
        try {
            int layout = W.layoutId(c, LAYOUT_ANIM);
            if (layout == 0) {
                return null;
            }
            RemoteViews v = new RemoteViews(c.getPackageName(), layout);
            boolean tomorrow = W.tomorrowView(c, widgetId);
            labelButton(v, c);
            playFlip(v, c, tomorrow);
            int flip = W.id(c, "widget_toggle_flip");
            if (flip != 0) {
                v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            }
            markAnim();
            return v;
        } catch (Throwable t) {
            return null;
        }
    }
}
