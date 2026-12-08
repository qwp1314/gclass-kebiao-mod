package com.gclass.wpatch;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.widget.RemoteViews;

/** 4×2「今日课表」大卡：可滑动列表，每行带倒计时 */
public class BigProvider extends AppWidgetProvider {

    public static final String ACTION_TOGGLE = "com.arousx.gdbtu_kebiao.TOGGLE_LIST_MODE";

    @Override
    public void onUpdate(Context c, AppWidgetManager mgr, int[] ids) {
        for (int id : ids) {
            RemoteViews v = build(c, id);
            if (v != null) {
                mgr.updateAppWidget(id, v);
            }
            int list = W.id(c, "widget_list");
            if (list != 0) {
                mgr.notifyAppWidgetViewDataChanged(id, list);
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

    static RemoteViews build(Context c, int widgetId) {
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
        int headerId = W.id(c, "tv_list_header");
        if (headerId != 0) {
            v.setTextViewText(headerId, W.header(c));
        }
        // 右上角按钮显示当前是哪一栏：今日栏写「今日」，明日栏写「明日」，点一下切到另一栏
        int toggleId = W.id(c, "widget_mode_toggle");
        if (toggleId != 0) {
            v.setViewVisibility(toggleId, 0);
            v.setTextViewText(toggleId, tomorrow ? "明日" : "今日");
            Intent tg = new Intent(c, ModeReceiver.class);
            tg.setAction(ACTION_TOGGLE);
            PendingIntent tp = PendingIntent.getBroadcast(c, 502,
                    tg, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(toggleId, tp);
        }

        boolean stale = W.stale(c);
        boolean empty = W.rows(c).isEmpty();
        int blockId = W.id(c, "tv_list_empty_block");
        int emptyId = W.id(c, "tv_list_empty");
        int emptySubId = W.id(c, "tv_list_empty_sub");
        int listId = W.id(c, "widget_list");
        String state = W.prefs(c).getString("widget_today_state", "");
        String line1;
        String line2 = "点我查看整周课表";
        if (stale) {
            line1 = "课表待刷新";
            line2 = "打开 App 同步一下";
        } else if (tomorrow) {
            line1 = "明日暂无排课";
        } else if ("done".equals(state)) {
            line1 = "今日的课都上完了";
            line2 = "好好休息 · 点我查看整周课表";
        } else {
            line1 = "今日暂无排课";
        }
        if (blockId != 0) {
            v.setViewVisibility(blockId, empty ? 0 : 8);
        }
        if (emptyId != 0) {
            v.setTextViewText(emptyId, line1);
        }
        if (emptySubId != 0) {
            v.setTextViewText(emptySubId, line2);
        }
        if (listId != 0) {
            v.setViewVisibility(listId, empty ? 8 : 0);
            Intent svc = new Intent(c, RowService.class);
            svc.putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId);
            // 视图编进 URI：切换「今日/明日」时身份不同，列表必定重新绑定当前那一栏
            svc.setData(Uri.parse("gclass://rows/" + widgetId
                    + (tomorrow ? "?v=tomorrow" : "?v=today")));
            v.setRemoteAdapter(listId, svc);
            v.setEmptyView(listId, emptyId);

            Intent click = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
            if (click != null) {
                click.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
                PendingIntent tpl = PendingIntent.getActivity(c, 601, click,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                v.setPendingIntentTemplate(listId, tpl);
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
}
