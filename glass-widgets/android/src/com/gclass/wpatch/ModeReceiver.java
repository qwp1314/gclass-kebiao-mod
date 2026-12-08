package com.gclass.wpatch;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 大卡右上角「今日/明日」切换 */
public class ModeReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        boolean tomorrow = W.tomorrow(c);
        W.prefs(c).edit().putString("widget_mode", tomorrow ? "auto" : "tomorrow").commit();
        Tick.refreshAll(c);
    }
}
