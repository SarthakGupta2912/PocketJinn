package com.example.jinn;

import android.os.Bundle;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;


/**
 * Contract entry for create_note. With a "title" extra it saves and
 * finishes (the Pocket Jinn path); without one it shows a small form.
 */
public class CreateNoteActivity extends android.app.Activity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        String title = getIntent() == null ? "" : getIntent().getStringExtra("title");
        if (title != null && !title.trim().isEmpty()) {
            NoteStore.addNote(this, title);
            Toast.makeText(this, "Note created: " + title.trim(), Toast.LENGTH_SHORT).show();
            finish();
            return;
        }

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int padding = 48;
        root.setPadding(padding, padding, padding, padding);

        TextView heading = new TextView(this);
        heading.setText("Create a note");
        heading.setTextSize(22);
        heading.setContentDescription("Create a note heading");
        root.addView(heading);

        EditText input = new EditText(this);
        input.setHint("Note title");
        input.setContentDescription("Note title input");
        root.addView(input);

        Button save = new Button(this);
        save.setText("Save note");
        save.setContentDescription("Save note button");
        save.setOnClickListener(view -> {
            NoteStore.addNote(CreateNoteActivity.this, input.getText().toString());
            Toast.makeText(CreateNoteActivity.this, "Note created",
                    Toast.LENGTH_SHORT).show();
            finish();
        });
        root.addView(save);

        setContentView(root);
    }
}
