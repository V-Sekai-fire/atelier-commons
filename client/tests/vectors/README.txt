predict_golden.csv is the file of that name from https://github.com/V-Sekai-fire/contract-entity-packet at commit
052a3d113d97386e4ab4c9ff33cef15a9ac8e6a0 (MIT, see that repository's LICENSE), byte for byte:
sha256 eebd8a2345ebb7d62d97b2981ab9cf3a975706758935a72a37d7239890ead7b3. It is the output of that repository's
EntityPacket/EmitPredict.lean; nothing here generates or alters it.

The vectors for the party's seeded schedule and for what the party features are not here: each is one copy that
the authority's side reads too, at layers/vsekaiCommons/design/party_vectors.json and featured_vectors.json,
outside this project. Each was written by a second program from the statement of the rule at the head of
cube_sandbox/party_schedule.gd and cube_sandbox/featuring.gd. Both rules are provisional. The checks read them
there, or in the directory named with --vectors=DIR.

predict_golden.csv.import tells the engine to leave the .csv alone; without it the engine takes it for a table of
translations and writes files beside it.
