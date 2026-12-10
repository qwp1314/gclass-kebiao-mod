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
        try {
            return buildInner(c, widgetId, playPass);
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
     * 只做「显隐 + 翻页 + 按钮文字」的轻量帧，不含 setRemoteAdapter。
     * 每次整卡 build 都会重新绑一次列表适配器，列表在重绑时自己会挪半行再回位，
     * 看起来就是切换时跳一下。切页这两帧只动显隐，适配器保持不动，就不会跳。
     */
    static RemoteViews buildSwap(Context c, boolean tomorrow) {
        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);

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

        int pgToday = W.id(c, "page_still_today");
        int pgTomorrow = W.id(c, "page_still_tomorrow");
        int fwd = W.id(c, "widget_flipper");
        int rev = W.id(c, "widget_flipper_rev");
        int togM = W.id(c, "widget_toggle_m");
        int togT = W.id(c, "widget_toggle_t");

        boolean animate = W.prefs(c).getInt("widget_view_seq", 0)
                != W.prefs(c).getInt("widget_view_rendered", -1);
        if (animate) {
            W.prefs(c).edit().putInt("widget_view_rendered",
                    W.prefs(c).getInt("widget_view_seq", 0)).commit();
            if (togM != 0) {
                v.setTextViewText(togM, "今日");
            }
            if (togT != 0) {
                v.setTextViewText(togT, "明日");
            }
            if (flip != 0) {
                v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            }
            if (pgToday != 0) {
                v.setViewVisibility(pgToday, 4);
            }
            if (pgTomorrow != 0) {
                v.setViewVisibility(pgTomorrow, 4);
            }
            if (tomorrow) {
                if (rev != 0) {
                    v.setViewVisibility(rev, 4);
                    v.setInt(rev, "setDisplayedChild", 0);
                }
                if (fwd != 0) {
                    v.setViewVisibility(fwd, 0);
                    v.setInt(fwd, "setDisplayedChild", 1);
                }
            } else {
                if (fwd != 0) {
                    v.setViewVisibility(fwd, 4);
                    v.setInt(fwd, "setDisplayedChild", 0);
                }
                if (rev != 0) {
                    v.setViewVisibility(rev, 0);
                    v.setInt(rev, "setDisplayedChild", 1);
                }
            }
        } else {
            String label = tomorrow ? "明日" : "今日";
            if (togM != 0) {
                v.setTextViewText(togM, label);
            }
            if (togT != 0) {
                v.setTextViewText(togT, label);
            }
            if (fwd != 0) {
                v.setViewVisibility(fwd, 4);
                v.setInt(fwd, "setDisplayedChild", 0);
            }
            if (rev != 0) {
                v.setViewVisibility(rev, 4);
                v.setInt(rev, "setDisplayedChild", 0);
            }
            if (pgToday != 0) {
                v.setViewVisibility(pgToday, tomorrow ? 8 : 0);
            }
            if (pgTomorrow != 0) {
                v.setViewVisibility(pgTomorrow, tomorrow ? 0 : 8);
            }
        }
        return v;
    }

    /**
     * 切页专用的「局部增量帧」：只改两页显隐 + 按钮文字，
     * 不含 setRemoteAdapter、不含 setDisplayedChild、不含列表数据。
     * 配合 {@link AppWidgetManager#partiallyUpdateAppWidget} 使用 —— 宿主把这几条
     * 指令直接打在已经膨胀好的视图树上，集合视图不会被重建，
     * 用户滑到的位置就能保住（整卡 updateAppWidget 会重建列表并回到顶部）。
     */
    // 播放帧：旧页先露出来（滑出才看得见），新页先清干净（滑入从零开始），
    // 最后让翻页器显示并切到第 1 页。翻页器的 mWhichChild 一直停在 1，
    // 用同一个值重设时 ViewFlipper 照样走一段 in/out 动画 —— 正好是卷轴那一下。
    private static void playPage(RemoteViews v, Context c, String flipper,
                                 String p0, String p1) {
        int f = W.id(c, flipper);
        int a = W.id(c, p0);
        int b = W.id(c, p1);
        if (a != 0) {
            v.setViewVisibility(a, 0);
        }
        if (b != 0) {
            v.setViewVisibility(b, 8);
        }
        if (f != 0) {
            v.setViewVisibility(f, 0);
            v.setInt(f, "setDisplayedChild", 1);
        }
    }

    // 静止帧：只摆可见性，绝不下 setDisplayedChild，所以永远不播动画。
    private static void stillPage(RemoteViews v, Context c, String flipper,
                                  String p0, String p1, boolean second) {
        int f = W.id(c, flipper);
        int a = W.id(c, p0);
        int b = W.id(c, p1);
        if (a != 0) {
            v.setViewVisibility(a, second ? 8 : 0);
        }
        if (b != 0) {
            v.setViewVisibility(b, second ? 0 : 8);
        }
        if (f != 0) {
            v.setViewVisibility(f, 0);
        }
    }

    static RemoteViews buildPartial(Context c, boolean tomorrow) {
        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);

        // 收尾帧只管一件事：把反向翻页器收起来。
        // 正向翻页器就停在动画刚落定的那一页上，这里一个指令都不许再碰它 ——
        // 一旦再下 setDisplayedChild，哪怕值没变，ViewFlipper 也会再播一段，
        // 用户看到的就是「切到了之后又重播一次」。
        int rev = W.id(c, "widget_flipper_rev");
        if (rev != 0) {
            v.setViewVisibility(rev, 8);
        }

        // 按钮同理：收尾帧不碰它的 setDisplayedChild，否则「缩成点→放大」会重播。
        int togM = W.id(c, "widget_toggle_m");
        int togT = W.id(c, "widget_toggle_t");
        if (togM != 0) {
            v.setTextViewText(togM, "今日");
        }
        if (togT != 0) {
            v.setTextViewText(togT, "明日");
        }
        return v;
    }

    static RemoteViews buildSwitchStart(Context c, boolean tomorrow) {
        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);

        int fwd = W.id(c, "widget_flipper");
        int rev = W.id(c, "widget_flipper_rev");
        // 正/反两个翻页器各管一个方向：今日→明日走正向，明日→今日走反向。
        // 播放前先把另一个藏掉，避免它压在卷轴上面。
        if (tomorrow) {
            if (rev != 0) {
                v.setViewVisibility(rev, 8);
            }
            playPage(v, c, "widget_flipper", "page_fwd_0", "page_fwd_1");
        } else {
            if (fwd != 0) {
                v.setViewVisibility(fwd, 8);
            }
            playPage(v, c, "widget_flipper_rev", "page_rev_0", "page_rev_1");
        }

        // 按钮和卷轴同一帧播「缩成点 → 放大成新字」。
        int togM = W.id(c, "widget_toggle_m");
        int togT = W.id(c, "widget_toggle_t");
        if (togM != 0) {
            v.setTextViewText(togM, "今日");
        }
        if (togT != 0) {
            v.setTextViewText(togT, "明日");
        }
        int flip = W.id(c, "widget_toggle_flip");
        if (flip != 0) {
            v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
        }
        return v;
    }

    static RemoteViews buildInner(Context c, int widgetId, boolean playPass) {
        int seq = W.prefs(c).getInt("widget_view_seq", 0);
        int rendered = W.prefs(c).getInt("widget_view_rendered", -1);
        boolean animate = seq != rendered;

        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_list_root");

        boolean tomorrow = W.tomorrowView(c);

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

        // 四页全部写最新内容：正向「今日/明日」、反向「明日/今日」。
        fillPage(v, c, widgetId, false, "");
        fillPage(v, c, widgetId, true, "_t");
        fillPage(v, c, widgetId, true, "_tr");
        fillPage(v, c, widgetId, false, "_r");

        int fwd = W.id(c, "widget_flipper");
        int rev = W.id(c, "widget_flipper_rev");
        int togM = W.id(c, "widget_toggle_m");
        int togT = W.id(c, "widget_toggle_t");
        if (togM != 0) {
            v.setTextViewText(togM, "今日");
        }
        if (togT != 0) {
            v.setTextViewText(togT, "明日");
        }

        if (animate) {
            // 点按触发的整卡刷新：走播放帧，把卷轴和按钮缩放都播出来。
            W.prefs(c).edit().putInt("widget_view_rendered", seq).commit();
            if (tomorrow) {
                if (rev != 0) {
                    v.setViewVisibility(rev, 8);
                }
                playPage(v, c, "widget_flipper", "page_fwd_0", "page_fwd_1");
            } else {
                if (fwd != 0) {
                    v.setViewVisibility(fwd, 8);
                }
                playPage(v, c, "widget_flipper_rev", "page_rev_0", "page_rev_1");
            }
            if (flip != 0) {
                v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            }
            Tick.play(c);
        } else {
            // 重建（分钟刷新 / 同步 / 回桌面）：只摆可见性，停在目标页，
            // 一个 setDisplayedChild 都不下，缓存里没有会滑动的指令，不会重播。
            if (rev != 0) {
                v.setViewVisibility(rev, 8);
            }
            stillPage(v, c, "widget_flipper", "page_fwd_0", "page_fwd_1", tomorrow);
            // 按钮也只摆可见性，不切 setDisplayedChild。
            if (togM != 0) {
                v.setViewVisibility(togM, tomorrow ? 8 : 0);
            }
            if (togT != 0) {
                v.setViewVisibility(togT, tomorrow ? 0 : 8);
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
