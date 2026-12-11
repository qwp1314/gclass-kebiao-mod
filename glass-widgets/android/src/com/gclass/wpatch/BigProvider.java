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
 * 两个 ViewFlipper 各放「今日/明日」两页，正向翻页器负责 今日→明日（左滑），
 * 反向翻页器负责 明日→今日（右滑），每次只显示对应方向的那个。
 */
public class BigProvider extends AppWidgetProvider {

    public static final String ACTION_TOGGLE = "com.arousx.gdbtu_kebiao.TOGGLE_LIST_MODE";

    @Override
    public void onUpdate(Context c, AppWidgetManager mgr, int[] ids) {
        try {
            W.rollover(c);
        } catch (Throwable ignored) {
        }
        for (int id : ids) {
            try {
                RemoteViews v = build(c, id);
                if (v != null) {
                    mgr.updateAppWidget(id, v);
                }
                notifyLists(c, mgr, id);
            } catch (Throwable ignored) {
            }
        }
        Tick.schedule(c);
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
     * 用户拉伸 / 缩放后 launcher 会回调这里。把新的尺寸记下来，
     * 之后重绘时以它为基准，避免刷新瞬间回退到默认 2 格再弹回去。
     */
    @Override
    public void onAppWidgetOptionsChanged(Context c, AppWidgetManager mgr,
            int widgetId, android.os.Bundle newOptions) {
        try {
            int minH = newOptions.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, -1);
            int maxH = newOptions.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, -1);
            int minW = newOptions.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, -1);
            if (minH > 0) {
                W.prefs(c).edit()
                        .putInt("widget_min_height_" + widgetId, minH)
                        .putInt("widget_max_height_" + widgetId, maxH)
                        .putInt("widget_min_width_" + widgetId, minW)
                        .commit();
            }
            RemoteViews v = build(c, widgetId);
            if (v != null) {
                mgr.updateAppWidget(widgetId, v);
            }
        } catch (Throwable ignored) {
        }
        super.onAppWidgetOptionsChanged(c, mgr, widgetId, newOptions);
    }

    static void notifyLists(Context c, AppWidgetManager mgr, int widgetId) {
        String[] lists = {"widget_list_m1", "widget_list_m2", "widget_list_t1", "widget_list_t2"};
        for (String name : lists) {
            int listId = W.id(c, name);
            if (listId != 0) {
                mgr.notifyAppWidgetViewDataChanged(widgetId, listId);
            }
        }
    }

    static RemoteViews build(Context c, int widgetId) {
        return build(c, widgetId, false);
    }

    static RemoteViews build(Context c, int widgetId, boolean playPass) {
        try {
            return buildInner(c, widgetId, playPass, false);
        } catch (Throwable t) {
            return fault(c, t);
        }
    }

    /**
     * 静止整卡：强制走静止分支，一定不带动画。
     * 必须是完整整卡（含八个 setRemoteAdapter），
     * 只发可见性指令的「轻量帧」在整卡替换后会让列表变空。
     */
    static RemoteViews buildStill(Context c, int widgetId) {
        try {
            return buildInner(c, widgetId, false, true);
        } catch (Throwable t) {
            return fault(c, t);
        }
    }

    /** 出异常时别让桌面留空白：把异常直接画到卡上，方便定位 */
    static RemoteViews fault(Context c, Throwable t) {
        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        String msg = t.getClass().getSimpleName() + ": " + t.getMessage();
        int h = W.id(c, "tv_list_header");
        if (h != 0) {
            v.setTextViewText(h, "组件异常");
        }
        int block = W.id(c, "tv_list_empty_block");
        int line = W.id(c, "tv_list_empty");
        int sub = W.id(c, "tv_list_empty_sub");
        if (block != 0) {
            v.setViewVisibility(block, 0);
        }
        if (line != 0) {
            v.setTextViewText(line, msg);
        }
        if (sub != 0) {
            v.setTextViewText(sub, "截图发我");
        }
        return v;
    }


    /**
     * 两个翻页器，各含同一页的两份。
     *
     * 静止刷新走整卡重建 —— ViewFlipper 膨胀后自然停在 child0，不设页号就绝不播动画；
     * 点按时额外发一条 setDisplayedChild(1)，新页从右侧滑入，正好播一次。
     * 这是最普通的小组件切页做法：不叠层、不需要底板、不碰任何反射方法。
     */
    private static final String FLIP_M = "widget_flip_m";
    private static final String FLIP_T = "widget_flip_t";

    /**
     * 动画窗口：这 620ms 内的整卡刷新全部跳过。
     * 分钟心跳、同步回来的数据都可能正好砸在卷轴播到一半的时候，
     * 那样会把动画直接定格成静态帧。
     */
    private static volatile long sAnimUntil = 0L;

    static void markAnim() {
        sAnimUntil = System.currentTimeMillis() + 620L;
    }

    static boolean inAnim() {
        return System.currentTimeMillis() < sAnimUntil;
    }

    private static void playFlip(RemoteViews v, Context c, boolean tomorrow) {
        int fi = W.id(c, tomorrow ? FLIP_T : FLIP_M);
        int oi = W.id(c, tomorrow ? FLIP_M : FLIP_T);
        if (oi != 0) {
            v.setViewVisibility(oi, 8);
        }
        if (fi != 0) {
            v.setViewVisibility(fi, 0);
            v.setInt(fi, "setDisplayedChild", 1);
        }
    }

    private static void stillFlip(RemoteViews v, Context c, boolean tomorrow) {
        int fm = W.id(c, FLIP_M);
        int ft = W.id(c, FLIP_T);
        // 只摆显隐、不碰页号：重建后的 child0 就是静止页
        if (fm != 0) {
            v.setViewVisibility(fm, tomorrow ? 8 : 0);
        }
        if (ft != 0) {
            v.setViewVisibility(ft, tomorrow ? 0 : 8);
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

    private static void bindToggle(RemoteViews v, Context c) {
        int flip = W.id(c, "widget_toggle_flip");
        int hit = W.id(c, "widget_toggle_hit");
        int touch = hit != 0 ? hit : flip;
        if (touch != 0) {
            Intent tg = new Intent(c, ModeReceiver.class);
            tg.setAction(ACTION_TOGGLE);
            PendingIntent tp = PendingIntent.getBroadcast(c, 502, tg,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(touch, tp);
        }
    }

    static RemoteViews buildInner(Context c, int widgetId, boolean playPass, boolean forceStill) {
        int seq = W.prefs(c).getInt("widget_view_seq", 0);
        int rendered = W.prefs(c).getInt("widget_view_rendered", -1);
        // playPass=true：点按切页那一下必播；forceStill=true：强制静止，绝不播
        boolean animate = !forceStill && (playPass || seq != rendered);

        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_list_root");

        boolean tomorrow = W.tomorrowView(c);
        bindToggle(v, c);

        // 八页全部写最新内容：正向两块画布是「今日|明日」，反向两块是「明日|今日」。
        // 四页：今日两份、明日两份（第二份专供点按那一下的滑入）
        fillPage(v, c, widgetId, false, "_m1");
        fillPage(v, c, widgetId, false, "_m2");
        fillPage(v, c, widgetId, true, "_t1");
        fillPage(v, c, widgetId, true, "_t2");

        labelButton(v, c);
        if (animate) {
            // 点按触发的整卡刷新：走播放帧。
            W.prefs(c).edit().putInt("widget_view_rendered", seq).commit();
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
            Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
            if (open != null) {
                open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
                PendingIntent pi = PendingIntent.getActivity(c, 701, open,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                v.setOnClickPendingIntent(root, pi);
            }
        }
        return v;
    }


    private static void bindList(RemoteViews v, Context c, int widgetId,
            String listName, String sfx, boolean tomorrow) {
        int listId = W.id(c, listName);
        if (listId == 0) {
            return;
        }
        boolean empty = W.rows(c, tomorrow).isEmpty();
        Intent i = new Intent(c, RowService.class);
        i.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
        i.setData(Uri.parse("gclass://rows/" + widgetId + "?v="
                + (tomorrow ? "tomorrow" : "today")));
        v.setRemoteAdapter(listId, i);
        // 列表和空提示在同一页里二选一：没课时把列表收起来，
        // 让空提示块（weight=1）占满这块区域
        v.setViewVisibility(listId, empty ? 8 : 0);
    }

    /** 每页都是「标题行 + 空态提示 + 144dp 的列表」：一屏 3 行，多了往下滑 */
    private static void fillPage(RemoteViews v, Context c, int widgetId,
            boolean pageTomorrow, String sfx) {
        String state = W.prefs(c).getString("widget_today_state", "");
        boolean stale = W.stale(c);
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
            v.setViewVisibility(blockId, empty ? 0 : 8);
        }
        bindList(v, c, widgetId, "widget_list" + sfx, sfx, pageTomorrow);
    }
}
