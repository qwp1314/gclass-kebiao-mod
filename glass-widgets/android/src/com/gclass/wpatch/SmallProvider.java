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

        long now = System.currentTimeMillis();
        Row r = W.pick(c, now);
        int badgeId = W.id(c, "tv_next_badge");
        int titleId = W.id(c, "tv_next_title");
        int countId = W.id(c, "tv_next_count");
        int roomId = W.id(c, "tv_next_room");
        int timeId = W.id(c, "tv_next_time");

        if (r == null) {
            if (badgeId != 0) v.setTextViewText(badgeId, "今天没有课了");
            if (titleId != 0) v.setTextViewText(titleId, "好好休息");
            if (roomId != 0) v.setTextViewText(roomId, "下节课同步后显示");
            if (timeId != 0) v.setTextViewText(timeId, "");
            if (countId != 0) v.setViewVisibility(countId, 8);
        } else {
            boolean inClass = now >= r.start && now <= r.end;
            String count = inClass
                    ? "上课中 · 剩 " + W.span(((r.end - now) / 60000L) + 1)
                    : "距上课 " + W.span((r.start - now) / 60000L);
            if (badgeId != 0) v.setTextViewText(badgeId, inClass ? "正在上课" : "下一节课");
            if (titleId != 0) v.setTextViewText(titleId, r.name);
            if (roomId != 0) v.setTextViewText(roomId, r.room.length() == 0 ? "教室待定" : r.room);
            if (timeId != 0) {
                v.setTextViewText(timeId, r.period.length() == 0
                        ? W.startText(r)
                        : W.startText(r) + " · " + r.period);
            }
            if (countId != 0) {
                v.setTextViewText(countId, count);
                int len = count.length();
                v.setTextViewTextSize(countId, 2, len <= 11 ? 14.0f : (len <= 14 ? 12.5f : 11.5f));
                v.setViewVisibility(countId, 0);
            }
        }

        if (root != 0) {
            Intent it = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
            if (it != null) {
                it.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
                PendingIntent pi = PendingIntent.getActivity(c, 501, it,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                v.setOnClickPendingIntent(root, pi);
            }
        }
        return v;
    }
}
