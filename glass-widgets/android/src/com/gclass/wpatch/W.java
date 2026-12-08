package com.gclass.wpatch;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Resources;
import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/** 组件公用：prefs 读取、行解析、时间窗、倒计时文案、深浅底图。 */
final class W {

    static final String PREFS = "HomeWidgetPreferences";
    static final int IN_CLASS = 2;
    static final int UPCOMING = 1;
    static final int PAST = 0;

    private W() {
    }

    static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    static int id(Context c, String name) {
        return c.getResources().getIdentifier(name, "id", c.getPackageName());
    }

    static int layoutId(Context c, String name) {
        return c.getResources().getIdentifier(name, "layout", c.getPackageName());
    }

    static int drawableId(Context c, String name) {
        return c.getResources().getIdentifier(name, "drawable", c.getPackageName());
    }

    /** 跟随系统深浅色 */
    static boolean night(Context c) {
        try {
            return (c.getResources().getConfiguration().uiMode & 0x30) == 0x20;
        } catch (Throwable t) {
            return false;
        }
    }

    static int bg(Context c, boolean hero) {
        Resources r = c.getResources();
        String pkg = c.getPackageName();
        String base = hero ? "widget_bg_hero_" : "widget_bg_card_";
        String want = night(c) ? "dark" : "light";
        int id = r.getIdentifier(base + want, "drawable", pkg);
        if (id == 0) {
            id = r.getIdentifier(hero ? "widget_bg_hero" : "widget_bg_card", "drawable", pkg);
        }
        return id;
    }

    static String view(Context c) {
        String v = prefs(c).getString("widget_view", "");
        if (v == null || v.length() == 0) {
            // 兼容旧版：从前用 widget_mode=tomorrow 表示手动切到了明日
            String m = prefs(c).getString("widget_mode", "");
            v = "tomorrow".equals(m) ? "tomorrow" : "today";
        }
        return v;
    }

    static boolean tomorrowView(Context c) {
        return "tomorrow".equals(view(c));
    }

    static String header(Context c) {
        return headerFor(c, tomorrowView(c));
    }

    /** 指定栏的标题 */
    static String headerFor(Context c, boolean tomorrowView) {
        String key = tomorrowView ? "widget_header_tomorrow" : "widget_header";
        String s = prefs(c).getString(key, "");
        if (s == null || s.length() == 0) {
            s = prefs(c).getString("widget_header", "");
        }
        return (s == null || s.length() == 0) ? "今日课表" : s;
    }

    /** 快照不是今天的（跨天没打开 App），列表不展示旧课 */
    static boolean stale(Context c) {
        String d = prefs(c).getString("widget_list_date", "");
        return d.length() > 0 && !d.equals(todayKey());
    }

    static boolean tomorrow(Context c) {
        return tomorrowView(c);
    }

    static List<Row> rows(Context c) {
        return rows(c, tomorrowView(c));
    }

    /** 按显式指定的视图取行，避免标题与列表来自不同一次读取 */
    static List<Row> rows(Context c, boolean tomorrowView) {
        List<Row> out = new ArrayList<Row>();
        String raw = prefs(c).getString(
                tomorrowView ? "widget_list_json_tomorrow" : "widget_list_json", "");
        if (raw == null || raw.length() == 0) {
            raw = prefs(c).getString("widget_list_json", "");
        }
        if (raw == null || raw.length() == 0) {
            return out;
        }
        try {
            JSONArray arr = null;
            if (raw.trim().startsWith("[")) {
                arr = new JSONArray(raw);
            } else {
                JSONObject obj = new JSONObject(raw);
                arr = obj.optJSONArray("rows");
            }
            if (arr == null) {
                return out;
            }
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) {
                    continue;
                }
                Row row = new Row();
                row.name = o.optString("name", "").trim();
                row.room = o.optString("room", "").trim();
                row.time = o.optString("time", "").trim();
                row.period = o.optString("periodLabel", "").trim();
                row.color = o.optInt("colorIndex", 0);
                long[] win = window(row.time);
                if (win == null) {
                    continue;
                }
                row.start = win[0];
                row.end = win[1];
                out.add(row);
            }
        } catch (Throwable ignored) {
        }
        Collections.sort(out, new Comparator<Row>() {
            @Override
            public int compare(Row a, Row b) {
                return a.start < b.start ? -1 : (a.start > b.start ? 1 : 0);
            }
        });
        return out;
    }

    /** 正在上的优先，其次最近未开始的一节 */
    /** 本地日期 yyyy-MM-dd，与 Dart 侧写的 widget_today_date 对齐 */
    static String todayKey() {
        Calendar cal = Calendar.getInstance();
        int y = cal.get(Calendar.YEAR);
        int m = cal.get(Calendar.MONTH) + 1;
        int d = cal.get(Calendar.DAY_OF_MONTH);
        String mm = m < 10 ? "0" + m : String.valueOf(m);
        String dd = d < 10 ? "0" + d : String.valueOf(d);
        return y + "-" + mm + "-" + dd;
    }

    static Row pick(Context c, long now) {
        List<Row> rows = rows(c);
        Row upcoming = null;
        for (Row r : rows) {
            if (now >= r.start && now <= r.end) {
                return r;
            }
            if (now < r.start) {
                upcoming = r;
                break;
            }
        }
        return upcoming;
    }

    /** "08:00 - 09:40" / "08:00-09:40" / "08:00" → [startMs, endMs] */
    static long[] window(String time) {
        if (time == null || time.length() == 0) {
            return null;
        }
        int dash = time.indexOf('-');
        String a = dash > 0 ? time.substring(0, dash).trim() : time.trim();
        String b = dash > 0 ? time.substring(dash + 1).trim() : "";
        int sa = minutes(a);
        if (sa < 0) {
            return null;
        }
        int sb = minutes(b);
        if (sb < 0) {
            sb = sa + 45;
        }
        long midnight = midnight();
        return new long[]{midnight + sa * 60000L, midnight + sb * 60000L};
    }

    static int minutes(String s) {
        if (s == null) {
            return -1;
        }
        int i = s.indexOf(':');
        if (i <= 0) {
            return -1;
        }
        try {
            int h = Integer.parseInt(s.substring(0, i).trim());
            String rest = s.substring(i + 1).trim();
            int m = 0;
            int end = 0;
            while (end < rest.length() && Character.isDigit(rest.charAt(end))) {
                end++;
            }
            if (end > 0) {
                m = Integer.parseInt(rest.substring(0, end));
            }
            if (h < 0 || h > 24 || m < 0 || m > 59) {
                return -1;
            }
            return h * 60 + m;
        } catch (Throwable t) {
            return -1;
        }
    }

    static long midnight() {
        Calendar cal = Calendar.getInstance();
        cal.set(Calendar.HOUR_OF_DAY, 0);
        cal.set(Calendar.MINUTE, 0);
        cal.set(Calendar.SECOND, 0);
        cal.set(Calendar.MILLISECOND, 0);
        return cal.getTimeInMillis();
    }

    static String span(long mins) {
        if (mins < 60) {
            return mins + " 分钟";
        }
        long h = mins / 60;
        long m = mins % 60;
        return m == 0 ? (h + " 小时") : (h + " 小时 " + m + " 分钟");
    }

    static String startText(Row r) {
        int dash = r.time.indexOf('-');
        return dash > 0 ? r.time.substring(0, dash).trim() : r.time;
    }

    /** 大卡行内：距上课 X / 上课中 · 剩 X / 已下课；明日栏只给时刻，不给倒计时 */
    static String rowCountdown(Context c, Row r, long now) {
        if (tomorrowView(c)) {
            return "明日 " + startText(r);
        }
        if (now < r.start) {
            long m = (r.start - now) / 60000L;
            return m <= 0 ? "马上上课" : "距上课 " + span(m);
        }
        if (now <= r.end) {
            return "上课中 · 剩 " + span(((r.end - now) / 60000L) + 1);
        }
        return "已下课";
    }

    static String rowMeta(Context c, Row r, long now) {
        String room = r.room.length() == 0 ? "教室待定" : r.room;
        return room + " · " + rowCountdown(c, r, now);
    }
}
