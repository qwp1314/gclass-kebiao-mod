package com.gclass.wpatch;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 大卡右上角「明日 / 今日」切换 */
public class ModeReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        boolean tomorrow = W.tomorrowView(c);
        W.prefs(c).edit()
                .putString("widget_view", tomorrow ? "today" : "tomorrow")
                .putInt("widget_view_seq", W.prefs(c).getInt("widget_view_seq", 0) + 1)
                .commit();
        Tick.refreshAll(c);
    }
}
