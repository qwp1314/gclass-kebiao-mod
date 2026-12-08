package com.gclass.wpatch;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

/** 2×2「下一节课」小卡：每分钟和大卡同一拍重算 */
public class SmallProvider extends AppWidgetProvider {

    @Override
    public void onUpdate(Context c, AppWidgetManager mgr, int[] ids) {
        W.rollover(c);
        for (int id : ids) {
            RemoteViews v = build(c);
            if (v != null) {
                mgr.updateAppWidget(id, v);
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

    static RemoteViews build(Context c) {
        int layout = W.layoutId(c, "widget_next_class");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_next_root");
        int bg = W.bg(c, true);
        if (root != 0 && bg != 0) {
            v.setInt(root, "setBackgroundResource", bg);
        }

        int badgeId = W.id(c, "tv_next_badge");
        int titleId = W.id(c, "tv_next_title");
        int countId = W.id(c, "tv_next_count");
        int roomId = W.id(c, "tv_next_room");
        int timeId = W.id(c, "tv_next_time");

        long now = System.currentTimeMillis();
        String d1 = W.prefs(c).getString("widget_small_date1", "");
        String d2 = W.prefs(c).getString("widget_small_date2", "");
        String today = W.todayKey();
        String prefix = "";
        boolean isTomorrow = false;
        if (d1.length() > 0 && d1.equals(today)) {
            prefix = "next1";
        } else if (d2.length() > 0 && d2.equals(today)) {
            prefix = "next2";
            isTomorrow = true;
        }

        if (prefix.length() == 0) {
            // 超过一天没打开过 App，旧快照不能当成今天的课
            if (badgeId != 0) v.setTextViewText(badgeId, "课表待刷新");
            if (titleId != 0) v.setTextViewText(titleId, "打开 App 同步一下");
            if (roomId != 0) v.setTextViewText(roomId, "同步后即显示今天的下一节");
            if (timeId != 0) v.setTextViewText(timeId, "");
            if (countId != 0) v.setViewVisibility(countId, 8);
            attachClick(c, v, root);
            return v;
        }

        String badge = W.prefs(c).getString(prefix + "_badge", "");
        String title = W.prefs(c).getString(prefix + "_title", "");
        String room = W.prefs(c).getString(prefix + "_room", "");
        String time = W.prefs(c).getString(prefix + "_time", "");
        String label = W.prefs(c).getString(prefix + "_label", "");

        if (badgeId != 0) v.setTextViewText(badgeId, badge.length() == 0 ? "今天没课" : badge);
        if (titleId != 0) v.setTextViewText(titleId, title.length() == 0 ? "好好休息" : title);
        if (roomId != 0) v.setTextViewText(roomId, room);

        int dash = time.indexOf('-');
        String startText = dash > 0 ? time.substring(0, dash).trim() : time;
        if (timeId != 0) {
            String text;
            if (isTomorrow) {
                text = startText.length() == 0 ? "明天见" : ("明日 " + startText);
            } else {
                text = startText.length() == 0 ? "" : startText;
            }
            if (label.length() > 0) {
                text = text.length() == 0 ? label : (text + " · " + label);
            }
            v.setTextViewText(timeId, text);
        }

        String count = "";
        if (!isTomorrow) {
            long[] win = W.window(time);
            if (win != null) {
                if (now >= win[0] && now <= win[1]) {
                    count = "上课中 · 剩 " + W.span(((win[1] - now) / 60000L) + 1);
                } else if (now < win[0]) {
                    count = "距上课 " + W.span((win[0] - now) / 60000L);
                } else {
                    count = "已下课";
                }
            }
        }
        if (countId != 0) {
            if (count.length() == 0) {
                v.setViewVisibility(countId, 8);
            } else {
                v.setTextViewText(countId, count);
                int len = count.length();
                v.setTextViewTextSize(countId, 2, len <= 11 ? 14.0f : (len <= 14 ? 12.5f : 11.5f));
                v.setViewVisibility(countId, 0);
            }
        }

        attachClick(c, v, root);
        return v;
    }

    private static void attachClick(Context c, RemoteViews v, int root) {
        if (root == 0) {
            return;
        }
        Intent it = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (it != null) {
            it.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            PendingIntent pi = PendingIntent.getActivity(c, 501, it,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(root, pi);
        }
    }
}
