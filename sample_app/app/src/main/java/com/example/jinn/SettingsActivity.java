package com.example.jinn;

import android.os.Bundle;
import android.widget.LinearLayout;
import android.widget.Switch;
import android.widget.TextView;


/** Demo settings screen with one labelled switch (agent-loop target). */
public class SettingsActivity extends android.app.Activity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int padding = 48;
        root.setPadding(padding, padding, padding, padding);

        TextView heading = new TextView(this);
        heading.setText("Demo settings");
        heading.setTextSize(22);
        heading.setContentDescription("Demo settings heading");
        root.addView(heading);

        Switch dark = new Switch(this);
        dark.setText("Dark theme");
        dark.setContentDescription("Dark theme switch");
        dark.setChecked(NoteStore.isDark(this));
        dark.setOnCheckedChangeListener((buttonView, isChecked) ->
                NoteStore.setDark(SettingsActivity.this, isChecked));
        root.addView(dark);

        setContentView(root);
    }
}
