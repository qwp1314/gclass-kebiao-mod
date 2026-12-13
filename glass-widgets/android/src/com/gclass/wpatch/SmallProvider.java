package com.gclass.wpatch;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

import java.util.List;

/** 2×2「下一节课」小卡：每分钟和大卡同一拍重算 */
public class SmallProvider extends AppWidgetProvider {

    @Override
    public void onUpdate(Context c, AppWidgetManager mgr, int[] ids) {
        try {
            W.rollover(c);
        } catch (Throwable ignored) {
        }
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
        try {
            return buildInner(c);
        } catch (Throwable t) {
            int layout = W.layoutId(c, "widget_next_class");
            if (layout == 0) {
                return null;
            }
            RemoteViews v = new RemoteViews(c.getPackageName(), layout);
            int b = W.id(c, "tv_next_badge");
            int ti = W.id(c, "tv_next_title");
            if (b != 0) {
                v.setTextViewText(b, "组件异常");
            }
            if (ti != 0) {
                v.setTextViewText(ti, t.getClass().getSimpleName() + ": " + t.getMessage());
            }
            return v;
        }
    }

    static RemoteViews buildInner(Context c) {
        int layout = W.layoutId(c, "widget_next_class");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_next_root");
        // 背景由布局里的 @drawable/widget_bg_* 决定，drawable-night 自动跟随系统深色，
        // 不再用代码按 night() 选图（组件进程的资源配置可能是旧的，会选错成浅色）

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

        String badge;
        String title;
        String room;
        String time;
        String label;
        String count = "";
        boolean tomorrowStyle = false;

        // 翻篇没执行时 widget_list_json 还是昨天的今日数据，
        // 这时别拿它按今天时间算倒计时，只用 next2 快照文案。
        boolean listFresh = today.equals(W.prefs(c).getString("widget_list_date", ""));
        List<Row> rows = listFresh ? W.rows(c, false)
                : java.util.Collections.<Row>emptyList();
        Row current = null;
        Row upcoming = null;
        for (Row r : rows) {
            if (now >= r.start && now < r.end) {
                current = r;
                break;
            }
            if (now < r.start && upcoming == null) {
                upcoming = r;
            }
        }
        Row show = current != null ? current : upcoming;
        if (show != null) {
            // 每分钟按真实时间重算：现在在上哪一节、下一节是哪一节。
            // 不能沿用 App 上次打开时写入的快照，否则上了一半还显示上一节。
            badge = current != null ? "正在上课" : "下一节课";
            title = show.name;
            room = show.room;
            time = show.time;
            label = show.period;
            if (current != null) {
                count = "剩 " + W.span((show.end - now + 59999L) / 60000L);
            } else {
                long diff = show.start - now;
                count = diff < 60000L ? "马上上课"
                        : "距上课 " + W.span((diff + 59999L) / 60000L);
            }
        } else {
            // 今天的课都上完了，退回 App 写入的快照（通常是明日第一节）
            badge = W.prefs(c).getString(prefix + "_badge", "");
            title = W.prefs(c).getString(prefix + "_title", "");
            room = W.prefs(c).getString(prefix + "_room", "");
            time = W.prefs(c).getString(prefix + "_time", "");
            label = W.prefs(c).getString(prefix + "_label", "");
            tomorrowStyle = isTomorrow;
            long[] win = W.window(time);
            if (!isTomorrow && win != null) {
                if (now >= win[0] && now < win[1]) {
                    count = "上课中 · 剩 " + W.span((win[1] - now + 59999L) / 60000L);
                } else if (now < win[0]) {
                    long diff = win[0] - now;
                    count = diff < 60000L ? "马上上课"
                            : "距上课 " + W.span((diff + 59999L) / 60000L);
                } else {
                    // 快照里还是第一节课但今天已经上完了，别把旧课当下一节挂着
                    badge = "今日已下课";
                    title = "今天的课都上完了";
                    room = "好好休息一下";
                    time = "";
                    label = "";
                    count = "";
                }
            }
        }

        if (badgeId != 0) {
            v.setTextViewText(badgeId, badge.length() == 0 ? "今天没课" : badge);
        }
        if (titleId != 0) {
            v.setTextViewText(titleId, title.length() == 0 ? "好好休息" : title);
        }
        if (roomId != 0) {
            v.setTextViewText(roomId, room);
        }

        int dash = time.indexOf('-');
        String startText = dash > 0 ? time.substring(0, dash).trim() : time;
        if (timeId != 0) {
            String text;
            if (tomorrowStyle) {
                text = startText.length() == 0 ? "明天见" : ("明日 " + startText);
            } else {
                text = startText.length() == 0 ? "" : startText;
            }
            if (label.length() > 0) {
                text = text.length() == 0 ? label : (text + " · " + label);
            }
            v.setTextViewText(timeId, text);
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

