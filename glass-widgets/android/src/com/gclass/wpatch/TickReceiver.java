package com.gclass.wpatch;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 每分钟一拍：两张卡同时重算；开机/改时间后重新排程 */
public class TickReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent intent) {
        String action = intent == null ? null : intent.getAction();
        if (Intent.ACTION_BOOT_COMPLETED.equals(action)
                || "android.intent.action.QUICKBOOT_POWERON".equals(action)) {
            Tick.schedule(c);
            return;
        }
        // 改系统时间/跨时区：立刻翻篇重算并重排整分钟闹钟，
        // refreshAll 内部 rollover + finally schedule。
        // ACTION_CATCHUP 是动画窗口跳过心跳后的一次性补刷，同样走 refreshAll。
        Tick.refreshAll(c);
    }
}
