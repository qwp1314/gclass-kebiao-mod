package com.gclass.wpatch;

import android.content.Intent;
import android.widget.RemoteViewsService;

/** 大卡列表的 RemoteViews 数据源 */
public class RowService extends RemoteViewsService {
    @Override
    public RemoteViewsFactory onGetViewFactory(Intent intent) {
        return new RowFactory(getApplicationContext());
    }
}
