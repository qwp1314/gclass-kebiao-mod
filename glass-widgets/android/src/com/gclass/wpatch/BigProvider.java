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
        // 布局里只有带后缀的 id（_m1/_m2/_t1/_t2），无后缀的查不到，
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
        return v;
    }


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

    /**
     * 点按那一帧：对「当前可见的那个 flipper」走一格。
     *
     * flip_m 的第 0 页是今日、第 1 页是明日，动画是「新页右入 / 旧页左出」；
     * flip_t 的第 0 页是明日、第 1 页是今日，动画是「新页左入 / 旧页右出」。
     * 两页各跑 220ms 同一条曲线，所以旧页滑出和新页滑入同时发生 ——
     * 这就是 App 内 PageView 的观感，不需要任何底板或叠层。
     */
    private static void playFlip(RemoteViews v, Context c, boolean tomorrow) {
        int fwd = W.id(c, FLIP_M);
        int rev = W.id(c, FLIP_T);
        int on = tomorrow ? fwd : rev;
        int off = tomorrow ? rev : fwd;
        if (off != 0) {
            // 另一个 flipper 收回第 0 页再藏起来：它此刻不可见，摆位不会露出动画
            v.setInt(off, "setDisplayedChild", 0);
            v.setViewVisibility(off, 8);
        }
        if (on != 0) {
            v.setViewVisibility(on, 0);
            v.setInt(on, "setDisplayedChild", 1);
        }
    }

    /**
     * 静止摆位：可见的那个 flipper 必须停在「第 0 页 = 当天」，
     * 这样下一次点按走一格，旧页正好是当前这一页。
     */
    private static void stillFlip(RemoteViews v, Context c, boolean tomorrow) {
        int fwd = W.id(c, FLIP_M);
        int rev = W.id(c, FLIP_T);
        if (fwd != 0) {
            v.setInt(fwd, "setDisplayedChild", 0);
            v.setViewVisibility(fwd, tomorrow ? 8 : 0);
        }
        if (rev != 0) {
            v.setInt(rev, "setDisplayedChild", 0);
            v.setViewVisibility(rev, tomorrow ? 0 : 8);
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

    /**
     * 两个 flipper，内容交错：flip_m 是「今日|明日」，flip_t 是「明日|今日」。
     *
     * 静止刷新走整卡重建，两个 flipper 都回到第 0 页、只留当天那个可见 ——
     * 不设页号就绝不播动画，所以「切完又重播」不会再出现。
     * 点按那一帧只对可见的那个走一格：旧页滑出、新页滑入同时进行，一按一播。
     */
    static RemoteViews buildInner(Context c, int widgetId, boolean playPass, boolean forceStill) {
        int seq = W.prefs(c).getInt("widget_view_seq", 0);
        // 默认值与 seq 一致：首次构建不要误走动画分支摆位
        int rendered = W.prefs(c).getInt("widget_view_rendered", seq);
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
        // 两个 flipper 的两页必须交错，否则「今日→明日」时旧页还是今日
        fillPage(v, c, widgetId, false, "_m1");
        fillPage(v, c, widgetId, true, "_m2");
        fillPage(v, c, widgetId, true, "_t1");
        fillPage(v, c, widgetId, false, "_t2");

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
        String ver = W.prefs(c).getString("widget_data_ver", "0");
        i.setData(Uri.parse("gclass://rows/" + widgetId + "?v="
                + (tomorrow ? "tomorrow" : "today")
                + "&ver=" + Uri.encode(ver == null ? "0" : ver)));
        v.setRemoteAdapter(listId, i);
        // 列表和空提示在同一页里二选一：没课时把列表收起来，
        // 让空提示块（weight=1）占满这块区域
        v.setViewVisibility(listId, empty ? 8 : 0);
    }

    /** 每页都是「标题行 + 空态提示 + 弹性高度列表」：随卡片拉伸，多了往下滑 */
    private static void fillPage(RemoteViews v, Context c, int widgetId,
            boolean pageTomorrow, String sfx) {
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
            v.setViewVisibility(blockId, empty ? 0 : 8);
        }
        bindList(v, c, widgetId, "widget_list" + sfx, sfx, pageTomorrow);
    }
}
