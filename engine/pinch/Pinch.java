import android.os.SystemClock;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.MotionEvent;
import java.lang.reflect.Method;

/**
 * 兩指縮放。Android 內建的 `input` 指令只能用一根手指，sendevent 在 Google Play 版模擬器又沒有權限。
 * 用法：CLASSPATH=/data/local/tmp/pinch.jar app_process / Pinch <中心x> <中心y> <起始半徑> <結束半徑> <毫秒>
 * 半徑由大到小＝地圖縮小。兩指一直在同一條斜線上，地圖才不會被轉歪。
 */
public class Pinch {
    static final float DX = 0.75f, DY = -0.66f;
    static Object manager;
    static Method inject;

    static void send(long down, int action, int fingers, float cx, float cy, float r) throws Exception {
        MotionEvent.PointerProperties[] p = new MotionEvent.PointerProperties[fingers];
        MotionEvent.PointerCoords[] c = new MotionEvent.PointerCoords[fingers];
        for (int i = 0; i < fingers; i++) {
            int sign = i == 0 ? -1 : 1;
            p[i] = new MotionEvent.PointerProperties();
            p[i].id = i;
            p[i].toolType = MotionEvent.TOOL_TYPE_FINGER;
            c[i] = new MotionEvent.PointerCoords();
            c[i].x = cx + sign * r * DX;
            c[i].y = cy + sign * r * DY;
            c[i].pressure = 1;
            c[i].size = 1;
        }
        MotionEvent e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, fingers, p, c,
                0, 0, 1, 1, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
        boolean ok = (Boolean) inject.invoke(manager, e, 2);      // 2＝等遊戲處理完
        e.recycle();
        if (!ok) throw new IllegalStateException("手勢沒有送達");
    }

    public static void main(String[] a) throws Exception {
        float cx = Float.parseFloat(a[0]), cy = Float.parseFloat(a[1]);
        float r0 = Float.parseFloat(a[2]), r1 = Float.parseFloat(a[3]);
        int ms = Integer.parseInt(a[4]), steps = Math.max(1, ms / 16);
        Class<?> k = Class.forName("android.hardware.input.InputManager");
        manager = k.getMethod("getInstance").invoke(null);
        inject = k.getMethod("injectInputEvent", InputEvent.class, int.class);

        int second = 1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT;
        long down = SystemClock.uptimeMillis();
        send(down, MotionEvent.ACTION_DOWN, 1, cx, cy, r0);
        send(down, MotionEvent.ACTION_POINTER_DOWN | second, 2, cx, cy, r0);
        float r = r0;
        try {
            for (int i = 1; i <= steps; i++) {
                Thread.sleep(16);
                r = r0 + (r1 - r0) * i / steps;
                send(down, MotionEvent.ACTION_MOVE, 2, cx, cy, r);
            }
        } finally {                                                // 一定要放開手指，不然之後的點擊會失靈
            send(down, MotionEvent.ACTION_POINTER_UP | second, 2, cx, cy, r);
            send(down, MotionEvent.ACTION_UP, 1, cx, cy, r);
        }
        System.out.println("OK");
    }
}
