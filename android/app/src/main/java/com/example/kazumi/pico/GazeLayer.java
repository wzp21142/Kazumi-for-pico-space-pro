package com.example.kazumi.pico;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RecordingCanvas;
import android.graphics.RenderNode;
import android.os.Build;
import android.util.SparseArray;
import android.view.MotionEvent;
import android.view.View;
import androidx.annotation.RequiresApi;
import java.util.ArrayList;
import java.util.Arrays;

/**
 * Draws a highlight for every control Flutter says can be pressed, and lets PICO show each one only
 * while that control is looked at.
 *
 * The layer never handles input: a pinch still lands on the Flutter view underneath. The app does
 * not learn where the eyes are either; the system fades each registered node in and out by itself.
 */
@RequiresApi(Build.VERSION_CODES.Q)
final class GazeLayer extends View {
    /** Numbers per target in {@link #show}: id, left, top, right, bottom, look, colour, size. */
    static final int STRIDE = 8;

    /**
     * Looks. A plate lies over a button, a fainter one over a slider. A thumb is a disc of the
     * target's colour and size in the middle of its box: a slider's dot, grown.
     */
    private static final int BUTTON = 0, SLIDER = 1, THUMB = 2;

    /** The glow around a thumb reaches this many times its radius. */
    private static final float THUMB_GLOW = 1.75f;

    private static final class Item {
        final RenderNode node;
        int width, height, look, colour, size;   // as last drawn; width 0 = not drawn yet

        Item(RenderNode node) {
            this.node = node;
        }
    }

    private final SparseArray<Item> items = new SparseArray<>();
    private final ArrayList<Item> order = new ArrayList<>();
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density;
    private int[] shown = new int[0];
    private boolean alwaysVisible;

    GazeLayer(Context context) {
        super(context);
        density = getResources().getDisplayMetrics().density;
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        PicoViews.drawsOwnTargets(this);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        return false;
    }

    @Override
    public boolean dispatchHoverEvent(MotionEvent event) {
        return false;
    }

    /**
     * Debug aid: paints every target all the time instead of only while it is looked at, so that a
     * screenshot shows what the eyes can pick.
     */
    void alwaysVisible(boolean visible) {
        if (visible == alwaysVisible) return;
        alwaysVisible = visible;
        int[] targets = shown;
        clear();   // nodes carry their gaze registration; start over
        show(targets);
    }

    /**
     * Replaces the targets.
     *
     * @param targets {@link #STRIDE} numbers each, in the Flutter view's pixels. They are drawn in
     *     this order, so later ones win where boxes overlap.
     */
    void show(int[] targets) {
        if (Arrays.equals(targets, shown)) return;
        SparseArray<Item> next = new SparseArray<>(targets.length / STRIDE);
        order.clear();
        for (int at = 0; at + STRIDE <= targets.length; at += STRIDE) {
            int id = targets[at], left = targets[at + 1], top = targets[at + 2];
            int width = targets[at + 3] - left, height = targets[at + 4] - top;
            int look = targets[at + 5], colour = targets[at + 6], size = targets[at + 7];
            if (width <= 0 || height <= 0 || next.get(id) != null) continue;
            Item item = items.get(id);
            if (item == null) item = new Item(register(id));
            item.node.setPosition(left, top, left + width, top + height);
            if (item.width != width || item.height != height || item.look != look
                    || item.colour != colour || item.size != size) {
                item.width = width;
                item.height = height;
                item.look = look;
                item.colour = colour;
                item.size = size;
                record(item);
            }
            next.put(id, item);
            order.add(item);
        }
        for (int i = 0; i < items.size(); i++) {
            if (next.get(items.keyAt(i)) == null) items.valueAt(i).node.discardDisplayList();
        }
        items.clear();
        for (int i = 0; i < next.size(); i++) items.put(next.keyAt(i), next.valueAt(i));
        shown = targets;
        invalidate();
    }

    void clear() {
        for (int i = 0; i < items.size(); i++) items.valueAt(i).node.discardDisplayList();
        items.clear();
        order.clear();
        shown = new int[0];
        invalidate();
    }

    private RenderNode register(int id) {
        RenderNode node = new RenderNode("Kazumi gaze target " + id);
        if (!alwaysVisible) PicoViews.gazeTarget(node);
        return node;
    }

    private void record(Item item) {
        RecordingCanvas canvas = item.node.beginRecording(item.width, item.height);
        try {
            if (item.look == THUMB) {
                paintThumb(canvas, item);
            } else {
                paintPlate(canvas, item.width, item.height, item.look == SLIDER ? 0x40a3a9b2 : 0x559aa1aa);
            }
        } finally {
            item.node.endRecording();
        }
    }

    private void paintPlate(Canvas canvas, int width, int height, int fill) {
        float radius = plateRadius(width, height);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(fill);
        canvas.drawRoundRect(1, 1, width - 1, height - 1, radius, radius, paint);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(Math.max(1f, density));
        paint.setColor(0x99e0e5eb);
        canvas.drawRoundRect(2, 2, width - 2, height - 2, radius, radius, paint);
    }

    /**
     * The plate takes the shape Material gives the control under it, which Flutter does not tell:
     * round for an icon button, a pill for a short button with a word on it, and slightly rounded
     * corners for rows, cards and fields.
     */
    private float plateRadius(int width, int height) {
        float shorter = Math.min(width, height), longer = Math.max(width, height);
        if (shorter <= 64 * density && longer <= shorter * 2.6f) return shorter / 2;
        return Math.min(shorter * .4f, 14 * density);
    }

    private void paintThumb(Canvas canvas, Item item) {
        float x = item.width / 2f, y = item.height / 2f;
        paint.setStyle(Paint.Style.FILL);
        paint.setColor((item.colour & 0x00ffffff) | 0x48000000);
        canvas.drawCircle(x, y, item.size * THUMB_GLOW, paint);
        paint.setColor(item.colour | 0xff000000);
        canvas.drawCircle(x, y, item.size, paint);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        if (!canvas.isHardwareAccelerated()) return;
        for (Item item : order) {
            // When the window is stopped, as it is while the headset sleeps, the system throws away
            // everything that was drawn, these nodes' drawings included, and afterwards asks only
            // views to draw again. A node that stays on screen across that would be a target with
            // nothing to show.
            if (!item.node.hasDisplayList()) record(item);
            canvas.drawRenderNode(item.node);
        }
    }
}
