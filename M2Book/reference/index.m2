-- Assemble runtime facts with the book pages used for hover documentation.
-- Markdown remains editable prose; structured fields come from extraction.
hoverMarkdownFor = get

topKeep = set {
    "kind", "name", "normalized_name", "package", "class", "aliases", "extra_keys", "tags",
    "protected", "mutable", "source_location", "source",
    "typical_value", "methods", "options", "option_passing", "dispatch", "operator",
    "parent", "ancestors", "subtypes", "instances"}
-- Operator installations carry domain/typicalValue (not the old form/arity/side/
-- flexible, which now live in the top-level `operator` field).
methodKeep = set {"domain", "typicalValue", "exact", "returnInherited", "options", "option_passing",
    "source_location", "source"}
-- Options keep their shape, their `description` from the function's help, and
-- the node `documented_in` when another node documents them.
optionKeep = set {"key", "default", "defaultType", "valueType", "possibleValues", "description",
    "documented_in"}
projectOption = o -> if instance(o, HashTable) then new HashTable from select(pairs o, p -> optionKeep#?(p#0)) else o
projectOptions = os -> if instance(os, BasicList) then apply(toList os, projectOption) else os
projectMethod = m -> if instance(m, HashTable) then (
    mm := new MutableHashTable from select(pairs m, p -> methodKeep#?(p#0));
    if mm#?"options" then mm#"options" = projectOptions mm#"options";
    new HashTable from mm) else m
compressRecord = rec -> (
    h := new MutableHashTable from select(pairs rec, p -> topKeep#?(p#0));
    if h#?"methods" and instance(h#"methods", BasicList) then
        h#"methods" = apply(toList h#"methods", projectMethod);
    if h#?"options" and instance(h#"options", BasicList) then
        h#"options" = projectOptions h#"options";
    new HashTable from h)

-- Machine reference fields come from the facts base (not the page), so they are
-- bare names; qualify them to the canonical $package$name key (matching the
-- book references) using the facts index. Targets absent from the
-- corpus stay bare. References to types arrive already qualified by the
-- extractor, the only place that can tell same-named types apart.
factsIndex = new MutableHashTable
packageIndex = new MutableHashTable
qualKey = nm -> if instance(nm, String) and factsIndex#?nm then qualifiedKey(factsIndex#nm#0, nm) else nm
qualPackageKey = nm -> if instance(nm, String) and packageIndex#?nm
    then qualifiedKey(packageIndex#nm, nm) else qualKey nm
qualList = v -> if instance(v, BasicList) then apply(toList v, qualKey) else v
-- Scalar fields that name a documented object: `class` is a type, `package` is a
-- package, alongside `parent`/`typical_value`. All become $package$name keys so a
-- consumer can resolve them like any other reference (refName recovers the bare
-- name -- e.g. the package scope -- when needed).
scalarRefFields = {"parent", "typical_value", "class"}
machineRefFields = {"ancestors", "subtypes", "instances", "constructors", "common_operations"}
-- An option's documented type and the class of its default are references too.
-- Option types are qualified along with the other runtime references.
optionRefFields = {"valueType", "defaultType"}
qualifyOptions = os -> if not instance(os, BasicList) then os else apply(toList os, o ->
    if not instance(o, HashTable) then o else (
        oo := new MutableHashTable from o;
        scan(optionRefFields, f -> if oo#?f and instance(oo#f, String) then oo#f = qualKey oo#f);
        new HashTable from oo))
qualifyOptionRefs = rec -> (
    r := new MutableHashTable from rec;
    if r#?"options" then r#"options" = qualifyOptions r#"options";
    if r#?"methods" and instance(r#"methods", BasicList) then
        r#"methods" = apply(toList r#"methods", m ->
            if instance(m, HashTable) and m#?"options" then
                merge(m, hashTable {"options" => qualifyOptions m#"options"}, last)
            else m);
    new HashTable from r)
qualifyMachineRefs = rec -> (
    r := new MutableHashTable from rec;
    if r#?"source_location" and instance(r#"source_location", HashTable) then (
        location := new MutableHashTable from r#"source_location";
        if location#?"filename" and instance(location#"filename", String) then
            location#"filename" = toAbsolutePath location#"filename";
        r#"source_location" = new HashTable from location);
    scan(scalarRefFields, f -> if r#?f and instance(r#f, String) then r#f = qualKey r#f);
    if r#?"package" and instance(r#"package", String) then
        r#"package" = qualPackageKey r#"package";
    scan(machineRefFields, f -> if r#?f and instance(r#f, BasicList) then r#f = qualList r#f);
    if r#?"methods" and instance(r#"methods", BasicList) then
        r#"methods" = apply(toList r#"methods", m -> (
            if not instance(m, HashTable) then m else (
                mm := new MutableHashTable from m;
                if mm#?"source_location" and instance(mm#"source_location", HashTable) then (
                    location := new MutableHashTable from mm#"source_location";
                    if location#?"filename" and instance(location#"filename", String) then
                        location#"filename" = toAbsolutePath location#"filename";
                    mm#"source_location" = new HashTable from location);
                if mm#?"domain" and instance(mm#"domain", BasicList) then mm#"domain" = qualList mm#"domain";
                if mm#?"typicalValue" and instance(mm#"typicalValue", String) then mm#"typicalValue" = qualKey mm#"typicalValue";
                new HashTable from mm)));
    -- operator block carries reference keys in its assignment-form domains.
    if r#?"operator" and instance(r#"operator", HashTable) and r#"operator"#?"assignment" then (
        op := new MutableHashTable from r#"operator";
        op#"assignment" = apply(toList op#"assignment", a -> (
            if not instance(a, HashTable) then a else (
                aa := new MutableHashTable from a;
                if aa#?"domain" and instance(aa#"domain", BasicList) then aa#"domain" = qualList aa#"domain";
                new HashTable from aa)));
        r#"operator" = new HashTable from op);
    new HashTable from r)

-- ---------------------------------------------------------------------------
-- Main. Pair extracted facts with their book pages.
-- ---------------------------------------------------------------------------
-- Pages live under <package>/<kind>/<normalized>.md.
collectPages = dir -> flatten apply(
    select(readDirectory dir, e -> e =!= "." and e =!= ".."),
    e -> (
        p := dir | "/" | e;
        if isDirectory p then collectPages p
        -- SUMMARY.md is the nav file; _index.md are per-kind chapter parents
        -- (navigation only) -- neither is a documented object.
        else if match("\\.md$", e) and e =!= "SUMMARY.md" and e =!= "_index.md" then {p} else {}))

normalizedOf = path -> replace("\\.md$", "", last separate("/", path))
packageOf = (pagesDir, path) -> first separate("/", substring(#pagesDir + 1, path))

-- Pair the pages below pagesDir with the records of the facts file factsPath;
-- write every field to referencePath and the LSP index to indexPath, its meta
-- record listing the packages defaultLoaded; the number of records.
assembleReference = (pagesDir, factsPath, referencePath, indexPath, defaultLoaded) -> (
    scan({factsIndex, packageIndex}, table -> scan(keys table, key -> remove(table, key)));
    factsByKey := new MutableHashTable;
    scan(lines get factsPath, line -> (
        if #line == 0 then return;
        rec := fromJSON line;
        if rec =!= null and rec#?"normalized_name" and rec#"normalized_name" =!= null then (
            nn := toString rec#"normalized_name";
            pk := if rec#?"package" and rec#"package" =!= null
                then refName(toString rec#"package") else "Core";
            factsByKey#(pk, nn) = rec;
            kd := if rec#?"kind" and rec#"kind" =!= null
                then toString rec#"kind" else "object";
            if kd == "package" then packageIndex#nn = pk;
            -- Bare machine references are ambiguous when packages export the same
            -- name. Prefer Core, matching runtime dictionary construction; otherwise
            -- retain the first deterministic package occurrence.
            if not factsIndex#?nn or pk == "Core" then
                factsIndex#nn = (pk, kd)
        )));
    pages := collectPages pagesDir;
    -- (package, normalized_name) -> rendered hover Markdown. Both coordinates are
    -- required because independent packages may export the same bare name.
    hoverByKey := new MutableHashTable;
    scan(pages, path -> (
        normalized := normalizedOf path;
        packageName := packageOf(pagesDir, path);
        identity := (packageName, normalized);
        hoverByKey#identity = hoverMarkdownFor path;
        if not factsByKey#?identity then
            error("M2Book: no extracted facts for page ", path)));
    records := apply(values factsByKey, record -> qualifyOptionRefs qualifyMachineRefs record);
    sorted := apply(sort apply(#records, i -> (
        rec := records#i;
        packageName := if rec#?"package" and rec#"package" =!= null
            then refName(toString rec#"package") else "Core";
        (ascii packageName, ascii toString rec#"normalized_name", i, rec)
    )), t -> t#3);
    -- Full corpus: JSON Lines (one record per line).
    fullO := openOut referencePath;
    scan(sorted, rec -> fullO << toJSON rec << endl);
    close fullO;
    -- Combined LSP index: JSONL. First line is the meta record (the default-loaded
    -- baseline); each subsequent line is one compressed CompiledObject with its
    -- rendered hover `markdown` attached (omitted when undocumented). Schema in
    -- m2-index.schema.json. The markdown is a prose string -- attached AFTER
    -- compression/qualification so the reference-qualification passes never touch it.
    typeO := openOut indexPath;
    typeO << toJSON(new HashTable from {"kind" => "meta", "default_loaded" => defaultLoaded}) << endl;
    scan(sorted, rec -> (
        compiled := compressRecord rec;
        nn := if compiled#?"normalized_name" then toString compiled#"normalized_name";
        packageName := if compiled#?"package" and compiled#"package" =!= null
            then refName(toString compiled#"package") else "Core";
        identity := (packageName, nn);
        md := if nn =!= null and hoverByKey#?identity then hoverByKey#identity;
        if md =!= null and md =!= "" then
            compiled = new HashTable from append(pairs compiled, "markdown" => md);
        typeO << toJSON compiled << endl));
    close typeO;
    stderr << "-- assembled " << toString(#sorted) << " records from " << pagesDir
        << " (base " << factsPath << ")"
        << " -> " << referencePath << " (full), " << indexPath << " (LSP index, " << #defaultLoaded << " default-loaded)" << endl;
    #sorted
)
