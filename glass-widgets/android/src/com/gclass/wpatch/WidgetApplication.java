package com.gclass.wpatch;

import android.app.Application;
import android.content.res.Configuration;

/**
 * 手机按计划从深色切回浅色时，很多桌面只会重绘组件底图，不会重新拉取
 * RemoteViews 列表，大卡就会空着；用户点一下按钮触发新帧才恢复。
 * 进程还活着时这里立刻捕获 uiMode 变化并整卡重建；进程被回收时
 * 由 Tick 每分钟的心跳检测 widget_ui_mode 兜底。
 */
public class WidgetApplication extends Application {

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        try {
            int mode = newConfig.uiMode & Configuration.UI_MODE_NIGHT_MASK;
            // 只 peek：信号由 Tick 在全部卡交付成功后才 note，
            // 中途失败时下一分钟心跳还能 force 恢复隐藏页。
            if (W.uiModeChanged(this, mode)) {
                Tick.refreshForUiMode(this, mode);
            }
        } catch (Throwable ignored) {
        }
    }
}