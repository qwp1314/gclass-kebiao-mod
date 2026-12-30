package com.gclass.wpatch;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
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

    /** 系统当前深浅色模式（NIGHT_NO / NIGHT_YES） */
    static int uiMode(Context c) {
        try {
            int sys = Resources.getSystem().getConfiguration().uiMode
                    & Configuration.UI_MODE_NIGHT_MASK;
            if (sys != Configuration.UI_MODE_NIGHT_UNDEFINED) {
                return sys;
            }
        } catch (Throwable ignored) {
        }
        return c.getResources().getConfiguration().uiMode
                & Configuration.UI_MODE_NIGHT_MASK;
    }

    /**
     * 只看深浅色是否已切换、不记录。只刷新小卡的路径用它：
     * 若在这里 note 掉，大卡的心跳/Application 就看不到这次切换，
     * 不会整卡重建+notify 两页，隐藏页列表会继续空着。
     * 全局标记 widget_ui_mode 代表「大卡两页已按新深浅色恢复」，
     * 只能在全部大卡交付成功后 note（见 Tick/BigProvider）。
     */
    static synchronized boolean uiModeChanged(Context c, int mode) {
        return uiModeChanged(c, mode, "widget_ui_mode");
    }

    /**
     * 小卡自己的深浅色标记：切页路径只刷小卡时，靠它判断要不要
     * 绕指纹重建一次。不能用全局标记 peek 代替——全局信号要等
     * 心跳才消费，期间每次切页都会把小卡强制重建一遍（华为可能闪）。
     */
    static synchronized boolean smallUiModeChanged(Context c, int mode) {
        return uiModeChanged(c, mode, "widget_small_ui_mode");
    }

    private static boolean uiModeChanged(Context c, int mode, String key) {
        if (mode == Configuration.UI_MODE_NIGHT_UNDEFINED) {
            return false;
        }
        int last = prefs(c).getInt(key,
                Configuration.UI_MODE_NIGHT_UNDEFINED);
        return last != Configuration.UI_MODE_NIGHT_UNDEFINED && last != mode;
    }

    /**
     * 记录深浅色模式，返回 true 表示这次确实从深色切到了浅色（或反向）。
     * 首次记录只存基线，不算切换，避免刚装完就整卡重建。
     */
    static synchronized boolean noteUiMode(Context c, int mode) {
        return noteUiMode(c, mode, "widget_ui_mode");
    }

    /** 小卡按新深浅色重建交付后记录自己的标记，不碰全局标记。 */
    static synchronized boolean noteSmallUiMode(Context c, int mode) {
        return noteUiMode(c, mode, "widget_small_ui_mode");
    }

    private static boolean noteUiMode(Context c, int mode, String key) {
        if (mode == Configuration.UI_MODE_NIGHT_UNDEFINED) {
            return false;
        }
        SharedPreferences p = prefs(c);
        int last = p.getInt(key, Configuration.UI_MODE_NIGHT_UNDEFINED);
        if (last == mode) {
            return false;
        }
        p.edit().putInt(key, mode).commit();
        return last != Configuration.UI_MODE_NIGHT_UNDEFINED;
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
        // 清空课表后强制回今日页：Dart 清不了 per-widget 键，
        // Java 侧按 widget_mode=empty 兜底，别停在明日页。
        if ("empty".equals(prefs(c).getString("widget_mode", ""))) {
            return false;
        }
        return "tomorrow".equals(view(c));
    }

    /** 每张大卡各自的视图状态：先读 widget_view_<id>，没有再回退全局键（旧版/单卡） */
    static boolean tomorrowView(Context c, int widgetId) {
        if ("empty".equals(prefs(c).getString("widget_mode", ""))) {
            return false;
        }
        if (widgetId > 0) {
            String v = prefs(c).getString("widget_view_" + widgetId, "");
            if (v != null && v.length() > 0) {
                return "tomorrow".equals(v);
            }
        }
        return tomorrowView(c);
    }

    /** 指定栏的标题 */
    static String headerFor(Context c, boolean tomorrowView) {
        String key = tomorrowView ? "widget_header_tomorrow" : "widget_header";
        String s = prefs(c).getString(key, "");
        if (s == null || s.length() == 0) {
            // 明日标题缺失时别拿今日标题冒充，两页标题会一模一样
            return tomorrowView ? "明日课表" : "今日课表";
        }
        return s;
    }

    /** 快照不是今天的（跨天没打开 App），列表不展示旧课 */
    static boolean stale(Context c) {
        String d = prefs(c).getString("widget_list_date", "");
        return d.length() > 0 && !d.equals(todayKey());
    }

    static List<Row> rows(Context c) {
        return rows(c, tomorrowView(c));
    }

    /** 按显式指定的视图取行，避免标题与列表来自不同一次读取 */
    static List<Row> rows(Context c, boolean tomorrowView) {
        List<Row> out = new ArrayList<Row>();
        String raw = prefs(c).getString(
                tomorrowView ? "widget_list_json_tomorrow" : "widget_list_json", "");
        // 不回退到今日数据：明日键缺失/为空时明日页应为空，
        // 回退会把今天的课挂到明日页上。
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
                row.color = o.optInt("colorIndex", -1);
                long[] win = window(row.time);
                if (win == null) {
                    // 节次不在当前作息表里（time 形如 "-" / "-09:40"）：
                    // 不要把这节课从大卡上吞掉，保留行、时间窗压到当天末尾，
                    // 排序排到最后不占三行可见区首行，显示已下课
                    // 且不参与正在上课/下一节判断（start=end=24:00）。
                    row.start = midnight() + 24L * 3600000L;
                    row.end = row.start;
                } else {
                    row.start = win[0];
                    row.end = win[1];
                }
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

    /** 跨天自动翻篇：0 点后不打开 App，卡片也按新的一天显示 */
    static synchronized void rollover(Context c) {
        SharedPreferences p = prefs(c);
        String stored = p.getString("widget_list_date", "");
        String today = todayKey();
        if (stored == null || stored.length() == 0 || stored.equals(today)) {
            return;
        }
        long storedMs = parseDay(stored);
        long todayMs = parseDay(today);
        if (storedMs < 0 || todayMs < 0) {
            return;
        }
        long diff = daysBetween(stored, today);
        if (diff <= 0) {
            return;
        }
        SharedPreferences.Editor ed = p.edit();
        String tomorrowJson = p.getString("widget_list_json_tomorrow", null);
        // 翻篇后新的一天，「今日」「明日」都从 App 写好的学期快照里取，
        // 不用等 App 再打开，也不受“只存 7 天”的限制。
        // 快照里无课日写的是 "[]"（键存在），与“没有这天”（null）严格区分，
        // 否则周日没课会被误判成快照过期，还会把周一的课清掉。
        String nextJson = weekRows(p, dayKey(1));
        String todayRows = weekRows(p, today);
        // 明日未知时写的是占位 "[]" 且 tomorrow_state=stale，
        // 这种占位不能在第二天被当成「已知无课」晋升为今日。
        boolean canPromote = diff == 1 && tomorrowJson != null
                && tomorrowJson.trim().length() >= 2
                && !"stale".equals(p.getString("widget_tomorrow_state", ""));
        String actualToday = canPromote ? tomorrowJson : todayRows;
        // 标题一律换到当天（周次按学期起点推算）
        ed.putString("widget_header", headerForDay(p.getString("widget_header", ""), stored, today));
        ed.putString("widget_header_tomorrow", "明日 · " + dayLabel(1));
        if (actualToday != null) {
            ed.putString("widget_today_state", isEmptyRows(actualToday) ? "none" : "have");
            ed.putString("widget_tomorrow_state",
                    nextJson == null ? "stale" : (isEmptyRows(nextJson) ? "none" : "have"));
            ed.putString("widget_list_json", actualToday);
            ed.putString("widget_list_json_tomorrow", nextJson != null ? nextJson : "[]");
            ed.putString("widget_list_date", today);
            fillSmall(ed, "next1", actualToday, false);
            fillSmall(ed, "next2", nextJson, true);
            ed.putString("widget_small_date1", today);
            ed.putString("widget_small_date2", dayKey(1));
            // 翻篇等于换了数据：改一次版本号，逼桌面重建列表（否则仍显示旧的一批，出现空白）
            ed.putString("widget_data_ver", verForRollover(p) + "-r" + today);
        } else {
            // 快照也没有今天（App 很久没同步或已超出学期）：明确标 stale，
            // 日期戳推进到今天，避免每分钟重复翻篇写盘；明日若已知则保留。
            ed.putString("widget_today_state", "stale");
            ed.putString("widget_tomorrow_state",
                    nextJson == null ? "stale" : (isEmptyRows(nextJson) ? "none" : "have"));
            ed.putString("widget_list_json", "[]");
            ed.putString("widget_list_json_tomorrow", nextJson != null ? nextJson : "[]");
            ed.putString("widget_list_date", today);
            ed.putString("next1_badge", "课表待刷新");
            ed.putString("next1_title", "打开 App 同步一下");
            ed.putString("next1_room", "同步后即显示今天的下一节");
            ed.putString("next1_time", "");
            ed.putString("next1_label", "");
            fillSmall(ed, "next2", nextJson, true);
            if (nextJson == null) {
                // 明日也未知，别写成“明天没课”
                ed.putString("next2_badge", "课表待刷新");
                ed.putString("next2_title", "打开 App 同步一下");
                ed.putString("next2_room", "");
            }
            ed.putString("widget_small_date1", today);
            ed.putString("widget_small_date2", dayKey(1));
            ed.putString("widget_data_ver", verForRollover(p) + "-s" + today);
        }
        // 翻篇后所有大卡回到今日页，别停在昨晚切的明日页过夜误看日期
        ed.putString("widget_view", "today");
        for (String key : p.getAll().keySet()) {
            if (key.startsWith("widget_view_")) {
                ed.remove(key);
            }
        }
        ed.commit();
    }

    private static boolean isEmptyRows(String json) {
        return json == null || json.trim().length() <= 2;
    }

    /** 按某一天的 rows 生成小卡快照文案；rows 为 null/空时写无课文案 */
    private static void fillSmall(SharedPreferences.Editor ed, String prefix,
                                  String rowsJson, boolean tomorrow) {
        JSONObject first = null;
        JSONObject firstAny = null;
        if (rowsJson != null) {
            try {
                JSONArray arr = new JSONArray(rowsJson);
                for (int i = 0; i < arr.length(); i++) {
                    JSONObject o = arr.optJSONObject(i);
                    if (o == null) {
                        continue;
                    }
                    if (firstAny == null) {
                        firstAny = o;
                    }
                    // 跳过无效时间行（节次不在作息表），取第一条有效行，
                    // 别让小卡快照写成一节没时间的课。
                    if (window(o.optString("time", "")) != null) {
                        first = o;
                        break;
                    }
                }
                if (first == null) {
                    // 全部无效时才退回第一条，至少课名还在
                    first = firstAny;
                }
            } catch (Throwable ignored) {
            }
        }
        if (first == null) {
            ed.putString(prefix + "_badge", tomorrow ? "明天没课" : "今天没课");
            ed.putString(prefix + "_title", "好好休息");
            ed.putString(prefix + "_room", tomorrow ? "明后天暂无排课" : "点击查看整周课表");
            ed.putString(prefix + "_time", "");
            ed.putString(prefix + "_label", "");
            return;
        }
        ed.putString(prefix + "_badge", tomorrow ? "明日首节" : "下一节课");
        ed.putString(prefix + "_title", first.optString("name", ""));
        String room = first.optString("room", "");
        ed.putString(prefix + "_room", room.length() == 0 ? "教室待定" : room);
        ed.putString(prefix + "_time", first.optString("time", ""));
        ed.putString(prefix + "_label", first.optString("periodLabel", ""));
    }

    /**
     * 从「整学期快照」里取某一天的课程行。
     * 键存在但无课返回 "[]"；键不存在（超出学期/旧版快照）返回 null。
     */
    private static String weekRows(SharedPreferences p, String dayKey) {
        String raw = p.getString("widget_week_json", "");
        if (raw == null || raw.length() < 3) {
            return null;
        }
        try {
            JSONObject week = new JSONObject(raw);
            if (!week.has(dayKey)) {
                return null;
            }
            String rows = week.optString(dayKey, "[]");
            return rows == null || rows.trim().length() < 2 ? "[]" : rows;
        } catch (Throwable t) {
            return null;
        }
    }

    /** 去掉之前翻篇时追加的后缀，得到 App 写入的基础版本号 */
    private static String verForRollover(SharedPreferences p) {
        String cur = p.getString("widget_data_ver", "0");
        int cut = cur.length();
        int r = cur.indexOf("-r");
        int sIdx = cur.indexOf("-s");
        if (r >= 0) {
            cut = Math.min(cut, r);
        }
        if (sIdx >= 0) {
            cut = Math.min(cut, sIdx);
        }
        return cur.substring(0, cut);
    }

    /** 旧标题「第15周 · 周二 12/8」按储藏日期推算到 target 当天 */
    private static String headerForDay(String oldHeader, String storedDate, String targetDate) {
        long targetMs0 = parseDay(targetDate);
        int week = -1;
        if (oldHeader != null) {
            int i = oldHeader.indexOf('第');
            int j = oldHeader.indexOf('周');
            if (i >= 0 && j > i) {
                try {
                    week = Integer.parseInt(oldHeader.substring(i + 1, j).trim());
                } catch (Throwable ignored) {
                }
            }
        }
        if (week < 0) {
            // 旧标题没有周次（如空课表时的 "GClass"）：别编造第 1 周，只给日期
            return dayLabelOf(targetMs0);
        }
        long targetMs = parseDay(targetDate);
        Calendar cal = dayCalendar(storedDate);
        if (cal != null && targetMs > 0) {
            int dow = cal.get(Calendar.DAY_OF_WEEK);
            int dayOfWeekMonday = (dow == Calendar.SUNDAY) ? 7 : dow - 1;
            cal.add(Calendar.DAY_OF_YEAR, -(dayOfWeekMonday - 1));
            String weekStart = keyOf(cal);
            long add = daysBetween(weekStart, targetDate) / 7L;
            week += (int) add;
        }
        if (week < 1) {
            week = 1;
        }
        return "第" + week + "周 · " + dayLabelOf(targetMs);
    }

    private static String dayLabel(int offsetDays) {
        Calendar cal = Calendar.getInstance();
        cal.add(Calendar.DAY_OF_YEAR, offsetDays);
        return dayLabelOf(cal.getTimeInMillis());
    }

    private static String dayLabelOf(long ms) {
        Calendar cal = Calendar.getInstance();
        cal.setTimeInMillis(ms);
        String[] names = {"周日", "周一", "周二", "周三", "周四", "周五", "周六"};
        return names[cal.get(Calendar.DAY_OF_WEEK) - 1] + " "
                + (cal.get(Calendar.MONTH) + 1) + "/" + cal.get(Calendar.DAY_OF_MONTH);
    }

    static String dayKey(int offsetDays) {
        // Calendar 加天数，夏令时切换日也不会错一天（毫秒加法会）
        Calendar cal = Calendar.getInstance();
        cal.add(Calendar.DAY_OF_YEAR, offsetDays);
        return keyOf(cal);
    }

    private static String keyOf(Calendar cal) {
        int y = cal.get(Calendar.YEAR);
        int m = cal.get(Calendar.MONTH) + 1;
        int d = cal.get(Calendar.DAY_OF_MONTH);
        String mm = m < 10 ? "0" + m : String.valueOf(m);
        String dd = d < 10 ? "0" + d : String.valueOf(d);
        return y + "-" + mm + "-" + dd;
    }

    private static Calendar dayCalendar(String key) {
        if (key == null || key.length() < 8) {
            return null;
        }
        try {
            String[] parts = key.split("-");
            Calendar cal = Calendar.getInstance();
            cal.clear();
            cal.set(Integer.parseInt(parts[0]), Integer.parseInt(parts[1]) - 1,
                    Integer.parseInt(parts[2]));
            return cal;
        } catch (Throwable t) {
            return null;
        }
    }

    /** 日期差（天）：用 UTC 午夜算，夏令时 23/25 小时的一天也算 1 天 */
    private static long daysBetween(String fromKey, String toKey) {
        Calendar a = dayCalendar(fromKey);
        Calendar b = dayCalendar(toKey);
        if (a == null || b == null) {
            return 0;
        }
        long aUtc = utcMidnight(a);
        long bUtc = utcMidnight(b);
        return (bUtc - aUtc) / 86400000L;
    }

    private static long utcMidnight(Calendar cal) {
        Calendar utc = Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC"));
        utc.clear();
        utc.set(cal.get(Calendar.YEAR), cal.get(Calendar.MONTH),
                cal.get(Calendar.DAY_OF_MONTH));
        return utc.getTimeInMillis();
    }

    private static long parseDay(String key) {
        if (key == null || key.length() < 8) {
            return -1;
        }
        try {
            String[] parts = key.split("-");
            Calendar cal = Calendar.getInstance();
            cal.set(Integer.parseInt(parts[0]), Integer.parseInt(parts[1]) - 1, Integer.parseInt(parts[2]), 0, 0, 0);
            cal.set(Calendar.MILLISECOND, 0);
            return cal.getTimeInMillis();
        } catch (Throwable t) {
            return -1;
        }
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
        String s = dash > 0 ? r.time.substring(0, dash).trim() : r.time;
        // 无效时间行（"-"）别把横杠当时刻显示，退回节次
        return s.length() == 0 || "-".equals(s) ? r.period : s;
    }

    /** 大卡行内：距上课 X / 上课中 · 剩 X / 已下课；明日栏只给时刻，不给倒计时 */
    static String rowCountdown(Context c, Row r, long now) {
        return rowCountdown(c, r, now, tomorrowView(c));
    }

    /** 按“这一页是哪一栏”来算小字，不能跟着全局视图走，否则切页时两页的小字会一起变 */
    static String rowCountdown(Context c, Row r, long now, boolean tomorrowPage) {
        if (r.end <= r.start) {
            // 无效时间行没有真实时间窗，不给倒计时
            return tomorrowPage ? "明日 " + r.period : "时间待定";
        }
        if (tomorrowPage) {
            return "明日 " + startText(r);
        }
        if (now < r.start) {
            long diff = r.start - now;
            return diff < 60000L ? "马上上课"
                    : "距上课 " + span((diff + 59999L) / 60000L);
        }
        if (now < r.end) {
            return "上课中 · 剩 " + span((r.end - now + 59999L) / 60000L);
        }
        return "已下课";
    }

    static String rowMeta(Context c, Row r, long now) {
        return rowMeta(c, r, now, tomorrowView(c));
    }

    static String rowMeta(Context c, Row r, long now, boolean tomorrowPage) {
        String room = r.room.length() == 0 ? "教室待定" : r.room;
        return room + " · " + rowCountdown(c, r, now, tomorrowPage);
    }
}
