package com.gclass.wpatch;

import android.content.Context;
import android.widget.RemoteViews;
import android.widget.RemoteViewsService;

import java.util.ArrayList;
import java.util.List;

/** 逐行渲染：课名 / 教室·倒计时 / 开始时刻 + 左侧色条 */
final class RowFactory implements RemoteViewsService.RemoteViewsFactory {

    // 与 App 内 CoursePalette.presets 的 10 个 accent 一一对应，
    // 顺序不能乱：colorIndex=1 在 App 是绿色，组件也必须是绿色。
    private static final String[] BARS = {
            "widget_bar_0", "widget_bar_1", "widget_bar_2", "widget_bar_3", "widget_bar_4",
            "widget_bar_5", "widget_bar_6", "widget_bar_7", "widget_bar_8", "widget_bar_9"
    };

    private final Context ctx;
    private final boolean tomorrowView;
    private List<Row> rows = new ArrayList<Row>();

    RowFactory(Context c, boolean tomorrowView) {
        this.tomorrowView = tomorrowView;
        this.ctx = c;
    }

    @Override
    public void onCreate() {
        refresh();
    }

    @Override
    public void onDataSetChanged() {
        refresh();
    }

    private void refresh() {
        rows = W.rows(ctx, tomorrowView);
    }

    @Override
    public void onDestroy() {
        rows.clear();
    }

    @Override
    public int getCount() {
        return rows.size();
    }

    /** 异常/越界时返回空行而不是 null，RemoteViewsFactory 契约不接受 null */
    private RemoteViews emptyRow() {
        int layout = W.layoutId(ctx, "widget_row_item");
        if (layout == 0) {
            layout = android.R.layout.simple_list_item_1;
        }
        return new RemoteViews(ctx.getPackageName(), layout);
    }

    @Override
    public RemoteViews getViewAt(int pos) {
        try {
            return buildRow(pos);
        } catch (Throwable t) {
            return emptyRow();
        }
    }

    private RemoteViews buildRow(int pos) {
        if (pos < 0 || pos >= rows.size()) {
            return emptyRow();
        }
        int layout = W.layoutId(ctx, "widget_row_item");
        if (layout == 0) {
            return emptyRow();
        }
        RemoteViews v = new RemoteViews(ctx.getPackageName(), layout);
        Row r = rows.get(pos);
        long now = System.currentTimeMillis();

        int titleId = W.id(ctx, "item_title");
        int metaId = W.id(ctx, "item_meta");
        int timeId = W.id(ctx, "item_time");
        int barId = W.id(ctx, "item_bar");
        int cardId = W.id(ctx, "item_card");

        if (titleId != 0) v.setTextViewText(titleId, r.name);
        if (metaId != 0) v.setTextViewText(metaId, W.rowMeta(ctx, r, now, tomorrowView));
        if (timeId != 0) v.setTextViewText(timeId, W.startText(r));
        if (cardId != 0) {
            int card = W.drawableId(ctx, "widget_row_card");
            if (card != 0) v.setInt(cardId, "setBackgroundResource", card);
        }
        if (barId != 0) {
            // colorIndex=0 是合法颜色（海洋蓝），只有缺失（-1）时才按行序取色；
            // 负数脏数据先归一到 0..9，Java 取模对负数仍为负会越界崩行。
            int barIndex = r.color != -1
                    ? ((r.color % BARS.length) + BARS.length) % BARS.length
                    : pos % BARS.length;
            int bar = W.drawableId(ctx, BARS[barIndex]);
            if (bar != 0) v.setInt(barId, "setBackgroundResource", bar);
        }
        return v;
    }

    @Override
    public RemoteViews getLoadingView() {
        // 列表首次加载时给个占位行，避免卡片先空白一下再出内容
        int layout = W.layoutId(ctx, "widget_row_item");
        if (layout == 0) {
            return null;
        }
        RemoteViews v = new RemoteViews(ctx.getPackageName(), layout);
        int titleId = W.id(ctx, "item_title");
        int metaId = W.id(ctx, "item_meta");
        int timeId = W.id(ctx, "item_time");
        if (titleId != 0) v.setTextViewText(titleId, " ");
        if (metaId != 0) v.setTextViewText(metaId, " ");
        if (timeId != 0) v.setTextViewText(timeId, " ");
        return v;
    }

    @Override
    public int getViewTypeCount() {
        return 1;
    }

    @Override
    public long getItemId(int pos) {
        return pos;
    }

    @Override
    public boolean hasStableIds() {
        // 必须为 false：稳定 id 会让 RemoteViewsAdapter 复用旧行视图，
        // 切换「今日/明日」后列表不重新绑定，出现标题与内容对不上
        return false;
    }
}
