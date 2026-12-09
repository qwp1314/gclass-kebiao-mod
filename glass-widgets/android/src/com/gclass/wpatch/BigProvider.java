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
        W.rollover(c);
        for (int id : ids) {
            RemoteViews v = build(c, id);
            if (v != null) {
                mgr.updateAppWidget(id, v);
            }
            notifyLists(c, mgr, id);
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

    static void notifyLists(Context c, AppWidgetManager mgr, int widgetId) {
        String[] lists = {"widget_list", "widget_list_t", "widget_list_tr", "widget_list_r"};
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
        int seq = W.prefs(c).getInt("widget_view_seq", 0);
        int rendered = W.prefs(c).getInt("widget_view_rendered", -1);
        boolean animate = seq != rendered;

        // 点按和重建都用同一份布局（含两个翻页器）：
        // 宿主在布局 id 变化时会重建视图，正在播的动画会被当场换掉，
        // 所以「动画版 / 静态版两套布局」的写法会让卷轴效果整个消失。
        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_list_root");
        int bg = W.bg(c, false);
        if (root != 0 && bg != 0) {
            v.setInt(root, "setBackgroundResource", bg);
        }

        boolean tomorrow = W.tomorrowView(c);

        // 右上角切换按钮固定在卡片上，不随页面平移；点按才播「缩成点→放大成新字」
        int flip = W.id(c, "widget_toggle_flip");
        if (flip != 0) {
            Intent tg = new Intent(c, ModeReceiver.class);
            tg.setAction(ACTION_TOGGLE);
            PendingIntent tp = PendingIntent.getBroadcast(c, 502, tg,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(flip, tp);
        }

        if (animate) {
            W.prefs(c).edit().putInt("widget_view_rendered", seq).commit();
            fillPage(v, c, widgetId, false, "", "today", "f");
            fillPage(v, c, widgetId, true, "_t", "tomorrow", "f");
            fillPage(v, c, widgetId, true, "_tr", "tomorrow", "r");
            fillPage(v, c, widgetId, false, "_r", "today", "r");
            // 标题条与课程列表各一条卷轴：同拍启动、各自平移、各自裁剪
            int[] fwd = {W.id(c, "widget_flipper_head"), W.id(c, "widget_flipper_rows")};
            int[] rev = {W.id(c, "widget_flipper_head_rev"), W.id(c, "widget_flipper_rows_rev")};
            // 先把另一组藏起来并复位，再让目标组显示并 0->1 滑动。
            // 顺序很关键：同区域里两个翻页器叠在同一个 FrameLayout 里，
            // 先藏后滑可以保证滑出的一页不会被另一个可见的翻页器压住。
            if (flip != 0) {
                v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            }
            if (tomorrow) {
                hideReset(v, rev);
                showPlay(v, fwd);
            } else {
                hideReset(v, fwd);
                showPlay(v, rev);
            }
        } else {
            // 重建（分钟刷新 / 同步 / 返回桌面）：四个页面都填好，只切显隐，
            // 绝不调用 setDisplayedChild，所以永远不会重播滑动
            fillPage(v, c, widgetId, false, "", "today", "f");
            fillPage(v, c, widgetId, true, "_t", "tomorrow", "f");
            fillPage(v, c, widgetId, true, "_tr", "tomorrow", "r");
            fillPage(v, c, widgetId, false, "_r", "today", "r");
            int[] fwd2 = {W.id(c, "widget_flipper_head"), W.id(c, "widget_flipper_rows")};
            int[] rev2 = {W.id(c, "widget_flipper_head_rev"), W.id(c, "widget_flipper_rows_rev")};
            if (tomorrow) {
                visOnly(v, rev2, 0);
                visOnly(v, fwd2, 4);
            } else {
                visOnly(v, fwd2, 0);
                visOnly(v, rev2, 4);
            }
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

    /** 藏起来并复位到第 0 页，不播动画 */
    private static void hideReset(RemoteViews v, int[] ids) {
        for (int id : ids) {
            if (id != 0) {
                v.setViewVisibility(id, 4);
                v.setInt(id, "setDisplayedChild", 0);
            }
        }
    }

    /** 显示并从第 0 页滑到第 1 页，触发卷轴动画 */
    private static void showPlay(RemoteViews v, int[] ids) {
        for (int id : ids) {
            if (id != 0) {
                v.setViewVisibility(id, 0);
                v.setInt(id, "setDisplayedChild", 1);
            }
        }
    }

    /** 只切显隐，绝不调用 setDisplayedChild */
    private static void visOnly(RemoteViews v, int[] ids, int visibility) {
        for (int id : ids) {
            if (id != 0) {
                v.setViewVisibility(id, visibility);
            }
        }
    }

    /** sfx 是控件 id 后缀；uriView/uriPage 决定列表数据源指向哪一栏 */
    private static void fillPage(RemoteViews v, Context c, int widgetId,
            boolean pageTomorrow, String sfx, String uriView, String uriPage) {
        boolean stale = W.stale(c);
        String state = W.prefs(c).getString("widget_today_state", "");
        boolean empty = W.rows(c, pageTomorrow).isEmpty();

        int headerId = W.id(c, "tv_list_header" + sfx);
        if (headerId != 0) {
            v.setTextViewText(headerId, W.headerFor(c, pageTomorrow));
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

        int blockId = W.id(c, "tv_list_empty_block" + sfx);
        int emptyId = W.id(c, "tv_list_empty" + sfx);
        int emptySubId = W.id(c, "tv_list_empty_sub" + sfx);
        int listId = W.id(c, "widget_list" + sfx);

        if (blockId != 0) {
            v.setViewVisibility(blockId, empty ? 0 : 8);
        }
        if (emptyId != 0) {
            v.setTextViewText(emptyId, line1);
            v.setViewVisibility(emptyId, 0);
        }
        if (emptySubId != 0) {
            v.setTextViewText(emptySubId, line2);
            v.setViewVisibility(emptySubId, 0);
        }
        if (listId != 0) {
            v.setViewVisibility(listId, empty ? 8 : 0);
            Intent svc = new Intent(c, RowService.class);
            svc.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
            // 视图与页面编进 URI，四个列表各自独立绑定，切换后不会串内容
            String ver = W.prefs(c).getString("widget_data_ver", "");
            svc.setData(Uri.parse("gclass://rows/" + widgetId + "?v=" + uriView
                    + "&p=" + uriPage + "&d=" + (ver == null || ver.length() == 0 ? "0" : ver)));
            v.setRemoteAdapter(listId, svc);

            Intent click = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
            if (click != null) {
                click.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
                int rc = 601 + Math.abs((sfx.hashCode() % 50));
                PendingIntent tpl = PendingIntent.getActivity(c, rc, click,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                v.setPendingIntentTemplate(listId, tpl);
            }
        }
    }
}
