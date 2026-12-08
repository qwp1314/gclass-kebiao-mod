package com.gclass.wpatch;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.widget.RemoteViews;

/**
 * 4×2「今日课表」大卡：两页（今日 / 明日）放在 ViewFlipper 里，
 * 点右上角按钮切换时整块内容左右滑动换页，每页各有自己的标题与列表。
 */
public class BigProvider extends AppWidgetProvider {

    public static final String ACTION_TOGGLE = "com.arousx.gdbtu_kebiao.TOGGLE_LIST_MODE";

    @Override
    public void onUpdate(Context c, AppWidgetManager mgr, int[] ids) {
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
        int today = W.id(c, "widget_list");
        if (today != 0) {
            mgr.notifyAppWidgetViewDataChanged(widgetId, today);
        }
        int tomorrow = W.id(c, "widget_list_t");
        if (tomorrow != 0) {
            mgr.notifyAppWidgetViewDataChanged(widgetId, tomorrow);
        }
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
        int flipper = W.id(c, "widget_flipper");
        if (flipper != 0) {
            // 换页即换栏：0=今日页，1=明日页
            v.setInt(flipper, "setDisplayedChild", tomorrow ? 1 : 0);
        }

        fillPage(v, c, widgetId, false, tomorrow);
        fillPage(v, c, widgetId, true, tomorrow);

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

    /** pageTomorrow=true 填明日页，否则填今日页（控件 id 带 _t 后缀区分） */
    private static void fillPage(RemoteViews v, Context c, int widgetId,
            boolean pageTomorrow, boolean currentTomorrowView) {
        String sfx = pageTomorrow ? "_t" : "";
        boolean stale = W.stale(c);
        String state = W.prefs(c).getString("widget_today_state", "");
        boolean empty = W.rows(c, pageTomorrow).isEmpty();

        int headerId = W.id(c, "tv_list_header" + sfx);
        if (headerId != 0) {
            v.setTextViewText(headerId, W.headerFor(c, pageTomorrow));
        }

        // 按钮显示当前这一页是哪一栏，点一下换另一栏
        int toggleId = W.id(c, "widget_mode_toggle" + sfx);
        if (toggleId != 0) {
            v.setViewVisibility(toggleId, 0);
            v.setTextViewText(toggleId, pageTomorrow ? "明日" : "今日");
            Intent tg = new Intent(c, ModeReceiver.class);
            tg.setAction(ACTION_TOGGLE);
            PendingIntent tp = PendingIntent.getBroadcast(c, 502,
                    tg, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(toggleId, tp);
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
            // 视图编进 URI：切换「今日/明日」时身份不同，列表必定重新绑定当前那一栏
            svc.setData(Uri.parse("gclass://rows/" + widgetId
                    + (pageTomorrow ? "?v=tomorrow&p=t" : "?v=today&p=t")));
            v.setRemoteAdapter(listId, svc);

            Intent click = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
            if (click != null) {
                click.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
                PendingIntent tpl = PendingIntent.getActivity(c, 601 + (pageTomorrow ? 1 : 0), click,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                v.setPendingIntentTemplate(listId, tpl);
            }
        }
    }
}
