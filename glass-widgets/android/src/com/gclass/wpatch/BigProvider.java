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

    static RemoteViews buildInner(Context c, int widgetId, boolean playPass) {
        int seq = W.prefs(c).getInt("widget_view_seq", 0);
        int rendered = W.prefs(c).getInt("widget_view_rendered", -1);
        boolean animate = seq != rendered;

        // 点按和重建都必须用同一份布局（同一个 layout id）：
        // 宿主一旦发现 layout id 变了就会重新膨胀视图树，动画指令作用在
        // 还没挂上去的新树上会被直接丢掉 —— 这就是「第一下点按没动画」的根因。
        // 所以动画页（两个翻页器）和静态页（page_still_*）放在同一份布局里，
        // 靠显隐切换：静态帧里翻页器是 gone 且不触发滑动，动画帧里才让翻页器滑。
        int layout = W.layoutId(c, "widget_today_list");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(c.getPackageName(), layout);
        int root = W.id(c, "widget_list_root");
        // 背景由布局里的 @drawable/widget_bg_* 决定，drawable-night 自动跟随系统深色，
        // 不再用代码按 night() 选图（组件进程的资源配置可能是旧的，会选错成浅色）

        boolean tomorrow = W.tomorrowView(c);

        // 右上角切换按钮固定在卡片上，不随页面平移；点按才播「缩成点→放大成新字」
        int flip = W.id(c, "widget_toggle_flip");
        // 点击挂在比按钮更大的透明热区上，手指更容易点中
        int hit = W.id(c, "widget_toggle_hit");
        int touch = hit != 0 ? hit : flip;
        if (touch != 0) {
            Intent tg = new Intent(c, ModeReceiver.class);
            tg.setAction(ACTION_TOGGLE);
            PendingIntent tp = PendingIntent.getBroadcast(c, 502, tg,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            v.setOnClickPendingIntent(touch, tp);
        }

        if (animate) {
            W.prefs(c).edit().putInt("widget_view_rendered", seq).commit();
            fillPage(v, c, widgetId, false, "", "today", "f");
            fillPage(v, c, widgetId, true, "_t", "tomorrow", "f");
            fillPage(v, c, widgetId, true, "_tr", "tomorrow", "r");
            fillPage(v, c, widgetId, false, "_r", "today", "r");
            int fwd = W.id(c, "widget_flipper");
            int rev = W.id(c, "widget_flipper_rev");
            // 先把另一个翻页器藏起来并复位，再让目标翻页器显示并 0->1 滑动。
            // 顺序很关键：两个翻页器叠在同一个 FrameLayout 里，
            // 先藏后滑可以保证滑出的一页不会被另一个可见的翻页器压住。
            int togM = W.id(c, "widget_toggle_m");
            int togT = W.id(c, "widget_toggle_t");
            if (togM != 0) {
                v.setTextViewText(togM, "今日");
            }
            if (togT != 0) {
                v.setTextViewText(togT, "明日");
            }
            if (flip != 0) {
                v.setInt(flip, "setDisplayedChild", tomorrow ? 1 : 0);
            }
            // 先把静态页藏掉，再让翻页器滑；否则静态页会压住正在滑的两页
            int pgT0 = W.id(c, "page_still_today");
            int pgM0 = W.id(c, "page_still_tomorrow");
            if (pgT0 != 0) {
                v.setViewVisibility(pgT0, 4);
            }
            if (pgM0 != 0) {
                v.setViewVisibility(pgM0, 4);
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
            // 动画播完后补一帧静态帧，避免宿主把带指令的那份一直缓存着、回桌面就重播
            Tick.play(c);
        } else {
            // 重建（分钟刷新 / 同步 / 返回桌面）：静态页显隐 + 翻页器全部藏起来。
            // 缓存里绝不出现会真的滑动的指令，所以永远不会重播。
            fillPage(v, c, widgetId, false, "_s", "today", "f");
            fillPage(v, c, widgetId, true, "_st", "tomorrow", "f");
            String label = tomorrow ? "明日" : "今日";
            int togM2 = W.id(c, "widget_toggle_m");
            int togT2 = W.id(c, "widget_toggle_t");
            if (togM2 != 0) {
                v.setTextViewText(togM2, label);
            }
            if (togT2 != 0) {
                v.setTextViewText(togT2, label);
            }
            // 按钮这里绝对不能动 setDisplayedChild：一动就会播「缩点→放大」那套动画，
            // 回桌面重建时就成了按钮重播。静态帧只把两个子文字都写成当前栏，
            // 显示着的那一页自然就是对的。
            int pgToday = W.id(c, "page_still_today");
            int pgTomorrow = W.id(c, "page_still_tomorrow");
            int fwd2 = W.id(c, "widget_flipper");
            int rev2 = W.id(c, "widget_flipper_rev");
            // 翻页器先藏、再复位到第 0 页。
            // animateFirstView=false：新树上这次复位不会播动画；
            // 但它会把 ViewFlipper 的 mFirstTime 清掉，
            // 于是下一次点按的 0→1 就一定会真的滑起来（第一下也有动画）。
            if (fwd2 != 0) {
                v.setViewVisibility(fwd2, 4);
                v.setInt(fwd2, "setDisplayedChild", 0);
            }
            if (rev2 != 0) {
                v.setViewVisibility(rev2, 4);
                v.setInt(rev2, "setDisplayedChild", 0);
            }
            if (pgToday != 0) {
                v.setViewVisibility(pgToday, tomorrow ? 8 : 0);
            }
            if (pgTomorrow != 0) {
                v.setViewVisibility(pgTomorrow, tomorrow ? 0 : 8);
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

    /** sfx 是控件 id 后缀；uriView/uriPage 决定列表数据源指向哪一栏 */
    private static void fillPage(RemoteViews v, Context c, int widgetId,
            boolean pageTomorrow, String sfx, String uriView, String uriPage) {
        boolean stale = W.stale(c);
        String state = W.prefs(c).getString("widget_today_state", "");
        java.util.List<Row> rows = W.rows(c, pageTomorrow);
        boolean empty = rows.isEmpty();

        int headerId = W.id(c, "tv_list_header" + sfx);
        if (headerId != 0) {
            v.setTextViewText(headerId, W.headerFor(c, pageTomorrow)
                    + " · " + W.rows(c, pageTomorrow).size() + "节");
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
        int boxId = W.id(c, "row_box" + sfx);
        if (boxId != 0) {
            v.setViewVisibility(boxId, empty ? 8 : 0);
        }
        // 直接往固定行槽里塞文本：不走 RemoteViews 远程适配器，
        // 避免宿主绑定列表失败时整卡只剩标题。
        long now = System.currentTimeMillis();
        int maxRows = 4;
        for (int i = 0; i < maxRows; i++) {
            int slot = W.id(c, "row_slot" + i + sfx);
            if (slot == 0) {
                continue;
            }
            if (i >= rows.size()) {
                v.setViewVisibility(slot, 8);
                continue;
            }
            v.setViewVisibility(slot, 0);
            Row r = rows.get(i);
            int card = W.id(c, "row_card" + i + sfx);
            int cardBg = W.drawableId(c, "widget_row_card");
            if (card != 0 && cardBg != 0) {
                v.setInt(card, "setBackgroundResource", cardBg);
            }
            int title = W.id(c, "row_title" + i + sfx);
            if (title != 0) {
                v.setTextViewText(title, r.name);
            }
            int meta = W.id(c, "row_meta" + i + sfx);
            if (meta != 0) {
                String m = W.rowMeta(c, r, now, pageTomorrow);
                if (i == maxRows - 1 && rows.size() > maxRows) {
                    m = m + " · 还有" + (rows.size() - maxRows) + "节";
                }
                v.setTextViewText(meta, m);
            }
            int time = W.id(c, "row_time" + i + sfx);
            if (time != 0) {
                v.setTextViewText(time, W.startText(r));
            }
            int bar = W.id(c, "row_bar" + i + sfx);
            if (bar != 0) {
                String[] bars = {"widget_bar_blue", "widget_bar_red", "widget_bar_purple",
                        "widget_bar_green", "widget_bar_gold"};
                int idx = r.color != 0 ? Math.abs(r.color) : i;
                int barBg = W.drawableId(c, bars[idx % bars.length]);
                if (barBg != 0) {
                    v.setInt(bar, "setBackgroundResource", barBg);
                }
            }
        }
    }
}
