# Word lists in this folder

## medical.txt, phrases.txt and check_vocabulary.json

Selected from RadLex version 4.3 (Radiological Society of North America), using the preferred names and
synonyms of terms. RadLex itself is not altered; these files are a selection of its terms. `check_vocabulary.json` holds anatomy
and clinical-finding terms with their RadLex IDs, for the report checks.
RadLex is used under the RadLex License Agreement and Terms of Use, version 2.1.

**Before the app is given to anyone outside the team, the full text of that licence must be added to this
folder as `RADLEX_LICENSE.txt` and shown in the app's licences screen.** It could not be fetched
automatically when these files were made.

## english.txt

Ordinary English words (American and British spelling), taken from the `wamerican` and `wbritish` word lists,
which are built from SCOWL (Spell Checker Oriented Word Lists).

    Copyright 2000-2011 by Kevin Atkinson

    Permission to use, copy, modify, distribute and sell these word lists, the associated scripts, the output
    created from the scripts, and its documentation for any purpose is hereby granted without fee, provided
    that the above copyright notice appears in all copies and that both that copyright notice and this
    permission notice appear in supporting documentation. Kevin Atkinson makes no representations about the
    suitability of this array for any purpose. It is provided "as is" without express or implied warranty.

SCOWL is itself built from several sources, each with its own permissive notice; the full list is in the
`copyright` file of the `wamerican` package and must be shipped with the app's licences.

## medical_extra.txt

Radiology terms missing from the RadLex selection above (for example "thecal", "TIRADS",
"hydroureteronephrosis"), written by the project team. No third-party source.
