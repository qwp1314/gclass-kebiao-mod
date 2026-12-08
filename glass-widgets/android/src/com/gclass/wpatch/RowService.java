package com.gclass.wpatch;

import android.content.Intent;
import android.widget.RemoteViewsService;

/** 大卡列表的 RemoteViews 数据源 */
public class RowService extends RemoteViewsService {
    @Override
    public RemoteViewsFactory onGetViewFactory(Intent intent) {
        boolean tomorrow = intent != null
                && intent.getData() != null
                && "tomorrow".equals(intent.getData().getQueryParameter("v"));
        return new RowFactory(getApplicationContext(), tomorrow);
    }
}
