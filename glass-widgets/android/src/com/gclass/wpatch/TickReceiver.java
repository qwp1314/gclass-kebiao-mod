package com.gclass.wpatch;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 每分钟一拍：两张卡同时重算；开机后重新排程 */
public class TickReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        String action = intent == null ? null : intent.getAction();
        if (Intent.ACTION_BOOT_COMPLETED.equals(action) || "android.intent.action.QUICKBOOT_POWERON".equals(action)) {
            Tick.schedule(c);
            return;
        }
        if (Tick.ACTION_PLAY.equals(action)) {
            Tick.playRefresh(c);
            return;
        }
        Tick.refreshAll(c);
    }
}
