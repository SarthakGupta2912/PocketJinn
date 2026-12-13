package com.example.jinn;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;

import java.util.ArrayList;
import java.util.List;

/** Tiny notes + theme storage for the demo. Kept deliberately simple. */
final class NoteStore {
    private static final String PREFS = "jinn_demo";
    private static final String KEY_NOTES = "notes_json";
    private static final String KEY_DARK = "dark_theme";

    private NoteStore() {
    }

    static List<String> notes(Context context) {
        List<String> result = new ArrayList<>();
        String raw = prefs(context).getString(KEY_NOTES, "[]");
        try {
            JSONArray array = new JSONArray(raw == null ? "[]" : raw);
            for (int i = 0; i < array.length(); i++) {
                result.add(array.optString(i));
            }
        } catch (JSONException ignored) {
            // A damaged list simply starts empty.
        }
        return result;
    }

    static void addNote(Context context, String title) {
        String clean = title == null ? "" : title.trim();
        if (clean.isEmpty()) {
            return;
        }
        List<String> notes = notes(context);
        notes.add(clean);
        JSONArray array = new JSONArray();
        for (String note : notes) {
            array.put(note);
        }
        prefs(context).edit().putString(KEY_NOTES, array.toString()).apply();
    }

    static boolean isDark(Context context) {
        return prefs(context).getBoolean(KEY_DARK, false);
    }

    static void setDark(Context context, boolean dark) {
        prefs(context).edit().putBoolean(KEY_DARK, dark).apply();
    }

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }
}
