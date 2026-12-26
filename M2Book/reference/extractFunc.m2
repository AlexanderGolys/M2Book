
-- ---------------------------------------------------------------------------
-- Signature helpers. `methods f` returns a NumberedVerticalList of
-- Sequence values; each Sequence is `(name, ...domain-types)`. Installation
-- names spell its items as strings, `ring(Complex)`; the domain keeps each type
-- by its package-qualified key, `$Complexes$Complex`.
-- ---------------------------------------------------------------------------

signatureItems = sig -> if instance(sig, Sequence) then apply(toList sig, item -> toString item) else {toString sig}

methodDomainFromSignature = signature -> apply(drop(toList signature, 1), valueReferenceKey)

-- The installation name of the signature given by its items as strings.
methodNormalizedName = signature -> (
    methodName := if #signature == 0 then "" else first signature;
    domain := apply(drop(signature, 1), referenceKey);
    normalizedNameForRecordName(methodName) | "(" | demark(",", domain) | ")"
)

-- ---------------------------------------------------------------------------
-- Codomain extraction from per-installation doc entries.
-- The raw doc-node string for a method installation contains an `Outputs`
-- block whose first TO2/DocumentTag names the return type.
-- Pattern: Outputs => { ... TO2{new DocumentTag from {"TypeName",...} ...}
-- We extract the first TypeName after the Outputs key.
-- ---------------------------------------------------------------------------

codomainFromDocRaw = raw -> (
    if instance(raw, String) then
        if #raw != 0 then (
        outputsMatch := try regex("Outputs\\s*=>", raw);
        if outputsMatch =!= null and instance(outputsMatch, BasicList) then (
            if #outputsMatch > 0 then (
                tail := substring(outputsMatch#0#0, #raw, raw);
                tagMatch := try regex("DocumentTag from \\{\"([^\"]+)\"", tail);
                if tagMatch =!= null and instance(tagMatch, BasicList) then (
                    if #tagMatch > 1 then
                        substring(tagMatch#1#0, tagMatch#1#1, tail)
                )
            )
        )
    )
)

codomainForMethod = (methodKey, entriesByName) -> (
    baseName := first separate("\\(", methodKey);
    docEntries := entriesByName#(shortNameForRecordName(baseName)) ?? {};
    result := null;
    scan(docEntries, e -> (
        if e#Key == methodKey and e#?Raw and instance(e#Raw, String) then (
            raw := e#Raw;
            codomain := codomainFromDocRaw raw;
            if codomain =!= null and codomain =!= "" then
                result = codomain;
        )
    ));
    result
)

-- ---------------------------------------------------------------------------
-- Per-installation record. The v2 schema's `MethodDoc` extends
-- `CommonObjectDoc`, so each installation carries a subset of the base
-- fields plus method-specific ones. The full base field set is not
-- meaningful per-installation (no separate `last_update`, no separate
-- `v_added`); we carry the fields that are.
--
-- The codomain field is left null for now. M2 has no per-method return
-- type at runtime; the function-level `TypicalValue` is the closest
-- approximation and lives on the parent function. The plan note
-- `M2 Introspection Methods.md` flags this gap.
-- ---------------------------------------------------------------------------

-- A method installation: the shared method-level base specialised by domain and
-- typical value, plus any brief/description/examples specific to this method.
-- typicalValue is null when typicalValues has no concrete type (Thing excluded).
methodRecord = (signature, packageKey, typicalValue, brief, description, examples, sourceLoc) -> (
    installationName := methodNormalizedName signatureItems signature;
    installationNormalized := normalizeName installationName;
    rec := new MutableHashTable from methodBaseRecord(
        installationName, installationNormalized, packageKey,
        methodDomainFromSignature signature, typicalValue
    );
    rec#Brief = brief;
    rec#Description = description;
    rec#Examples = examples;
    rec#SourceLocation = sourceLoc;
    rec#Source = sourceTextFor sourceLoc;
    new HashTable from rec
)

methodHasOwnDocumentation = (signature, entriesByName) -> (
    items := signatureItems signature;
    methodKey := methodNormalizedName items;
    baseName := if #items > 0 then first items else "";
    any(docEntriesForName(entriesByName, baseName), entry -> (
        key := toString entry#Key;
        key === methodKey or last separate("::", key) === methodKey
    ))
)

-- `methodSource` is whatever `methods` should be queried on: the function value
-- for functions, the operator symbol for operators (`methods symbol +`).
methodRecords = (methodSource, sym, db, entriesByName) -> (
    ms := try methods methodSource;
    if ms === null or length ms == 0 then
        {}
    else (
        pkg := if sym =!= null then referenceKey(packageForSymbol sym);
        -- The function-level doc, to keep only the method content that differs
        -- from it (M2 falls back to the function doc for undocumented methods).
        fnH := if sym =!= null then helpForRecord(sym, toString sym);
        fb := briefFromHelp fnH;
        fd := descriptionFromHelp fnH;
        fe := examplesFromHelp fnH;
        apply(0..(length ms - 1), i -> (
            sig := ms#i;
            tv := if typicalValues#?sig and typicalValues#sig =!= Thing then valueReferenceKey typicalValues#sig;
            -- An undocumented installation inherits the parent help verbatim,
            -- so asking M2 to render it only to compare equal fields is wasted.
            mh := if methodHasOwnDocumentation(sig, entriesByName)
                then helpForInstallation(sym, sig)
                else fnH;
            mb := briefFromHelp mh;
            md := descriptionFromHelp mh;
            me := examplesFromHelp mh;
            merge(
                methodRecord(sig, pkg, tv,
                    if toString mb != toString fb then mb,
                    if md != fd then md else "",
                    if toString me != toString fe then
                        me
                    else
                        {},
                    methodSourceLocation sig
                ),
                installationOptionFields(sig, fnH),
                last
            )
        ))
    )
)

-- ---------------------------------------------------------------------------
-- Options. `methodOptions f` returns the option table the function was
-- created with; `Options` is the list of `[name, default]` pairs.
-- `TypicalValue` (capital T in M2) is the function-level return-type hint.
-- ---------------------------------------------------------------------------

-- TypicalValue `Thing` is the universal type -- it conveys no return-type
-- information, so treat it as no typical value (null) rather than recording it.
typicalValueRecord = value -> (
    optionTable := try methodOptions value;
    if optionTable =!= null and optionTable#?TypicalValue and optionTable#TypicalValue =!= Thing then
        valueReferenceKey optionTable#TypicalValue
)

-- The entries of help's "Optional inputs" synopsis section of a function, each
-- the parts of its line:
--
--     {TO2{"Gröbner basis algorithms", "Algorithm"}, TT " => ",
--      SPAN{"a ", TO2{Symbol, "symbol"}}, ", ", SPAN{"default value ", …}, ", ",
--      "possible values: ", …}
--
-- The name links the node documenting the option when that is not the
-- function's own; the type is `TT "..."` when undocumented; the rest after the
-- default describes the option.
optionalInputs = h -> (
    ul := if h =!= null then synopsisUL h;
    section := if ul =!= null then select(toList ul, li -> #li > 0 and
        instance(li#0, TO2) and li#0#1 === "Optional inputs") else {};
    nested := if #section > 0 then select(toList first section, c -> instance(c, UL)) else {};
    if #nested == 0 then {} else apply(toList first nested, li -> toList first toList li)
)

-- The name an option's line documents: a link's label, or the code it shows.
optionLineName = part -> if instance(part, TO2) then part#1 else codeNodeText part

-- The documentation help gives an option of a function: the type it documents,
-- its description, and the node documenting it when not the function's own;
-- each null when help says nothing. Documented types can be narrower than what
-- the function accepts (its default may not be an instance), so `defaultType`
-- records the default's own class beside them.
optionDocumentation = (h, optName) -> (
    line := select(optionalInputs h, parts -> #parts > 5 and
        optionLineName first parts === optName and codeNodeText parts#1 === " => ");
    if #line == 0 then return (null, null, null);
    parts := first line;
    typeLinks := select(toList parts#2, part -> instance(part, TO) or instance(part, TO2));
    description := stripWs concatenate apply(drop(parts, 6), docToText);
    (if #typeLinks > 0 then normalizeName linkTarget (first typeLinks)#0,
        if description != "" then description,
        if instance(first parts, TO2) then linkTarget (first parts)#0)
)

-- An option record: its default from the runtime option table, its
-- documentation from the function's help `h`.
optionEntry = (opt, h) -> (
    if instance(opt, Option) or instance(opt, Sequence) then (
        optName := toString first opt;
        (valueType, description, documentedIn) := optionDocumentation(h, optName);
        hashTable {
            Key => referenceKey(optName),
            Default => safeString last opt,
            DefaultType => valueReferenceKey class last opt,
            ValueType => valueType,
            Description => description ?? "",
            DocumentedIn => documentedIn,
            PossibleValues => {}
        }
    )
)

-- An option table holds `key => default` pairs, an option list `Option`s.
-- Keys may mix symbols and strings, which do not compare, so order by name.
optionRecords = (opts, h) -> (
    entries := if instance(opts, OptionTable) then last \ sort apply(pairs opts, opt -> (toString first opt, opt))
        else if instance(opts, BasicList) then toList opts
        else {};
    select(apply(entries, opt -> optionEntry(opt, h)), e -> e =!= null)
)

-- How a method function takes options, which decides the names a call may
-- pass: "table" accepts exactly the keys of its option table (`Options =>
-- {...}`), "open" (`Options => false`) passes any names as a table,
-- "forwarded" (`Options => true`) hands them to the installation the call
-- reaches, and "absent" takes none. Null when `methodOptions` cannot tell.
methodOptionPassing = value -> (
    optionTable := try methodOptions value;
    if optionTable =!= null and optionTable#?Options then (
        opts := optionTable#Options;
        if opts === null then "absent"
        else if opts === true then "forwarded"
        else if opts === false then "open"
        else "table"
    )
)

-- What a method function looks a method up by, as its `Dispatch` declares:
-- "Type" when it looks up its argument itself rather than the argument's
-- class, or a list of "Thing" and "Type" keying its arguments in order, past
-- which arguments are looked up by class. `lift` declares {Thing, Type, Type}:
-- `lift(f, QQ)` looks up `lift(class f, QQ)`. Null when every argument is
-- looked up by its class, the default, or `methodOptions` cannot tell.
methodDispatch = value -> (
    optionTable := try methodOptions value;
    dispatch := if optionTable =!= null and optionTable#?Dispatch then optionTable#Dispatch;
    if dispatch === Type then "Type"
    else if instance(dispatch, List) and member(Type, dispatch) then toString \ dispatch
)

-- The option table of the function installed for `signature`: a function
-- built as `{...} >> o -> ...` accepts exactly its keys, which is how the
-- installations of a forwarding method declare their options.
installationOptionFields = (signature, h) -> (
    installed := try lookup signature;
    opts := if installed =!= null then try options installed;
    if instance(opts, OptionTable) then hashTable {
        OptionPassing => "table",
        Options => optionRecords(opts, h)
    } else hashTable {}
)

methodOptionRecords = (value, h) -> (
    optionTable := try methodOptions value;
    opts := if optionTable =!= null and optionTable#?Options then optionTable#Options;
    optionRecords(opts, h)
)

-- ---------------------------------------------------------------------------
-- MethodFunctionDoc extension (kind "methodFunction"). Merged on top of the
-- CommonObjectDoc base, which already set kind from `recordKind`, so the
-- "kind" here is only a default for the dispatcher and is ignored by
-- fillMissingFields. Only method functions carry a `methods` array (their
-- per-domain installations) and `methodOptions`-derived options.
-- ---------------------------------------------------------------------------

funcExtras = (name, value, sym, db, entriesByName) -> (
    h := helpForRecord(sym, name);
    rec := new MutableHashTable from {
        Kind => "methodFunction",
        TypicalValueField => typicalValueRecord(value),
        DomainDescription => domainDescriptionFromHelp h,
        CodomainDescription => codomainDescriptionFromHelp h,
        Methods => {},
        Options => {},
        OptionPassing => methodOptionPassing value,
        Dispatch => methodDispatch value
    };
    methods := methodRecords(value, sym, db, entriesByName);
    if #methods > 0 then
        rec#Methods = methods;
    options := methodOptionRecords(value, h);
    if #options > 0 then
        rec#Options = options;
    new HashTable from rec
)

extractFunc = (name, sym, value, db, entriesByName) -> fillMissingFields(
    extractCommon(name, sym, value, db, entriesByName),
    funcExtras(name, value, sym, db, entriesByName)
)

-- ---------------------------------------------------------------------------
-- Plain FunctionDoc extension (kind "function"). A FunctionClosure /
-- CompiledFunction / Command / Manipulator / ScriptedFunctor has a single
-- body and supports NO method installation, so it carries no `methods` array.
-- Its return type, when M2 records one, lives in `typicalValues#value` (the
-- function value itself as key); `methodOptions`/`typicalValueRecord` ERROR on
-- non-method functions, so they are not used here. Options, when the closure
-- was built with them, come from the user-visible `options value` table.
-- ---------------------------------------------------------------------------

plainTypicalValue = value -> (
    if typicalValues#?value and typicalValues#value =!= Thing then
        valueReferenceKey typicalValues#value
)

plainOptionRecords = (value, h) -> optionRecords(try options value, h)

-- A function built as `{...} >> o -> ...` accepts exactly its option keys;
-- null for every other function, whose options are not recorded.
plainOptionPassing = value -> if instance(try options value, OptionTable) then "table"

-- Compiled builtins have no source body and usually expose no entry through
-- `methods`, so M2 cannot report their static call signature. Keep the small
-- set of signatures that are part of the language contract explicit here.
-- These records feed the LSP's callable-signature transport; they are not
-- per-domain M2 method installations.
curatedPlainSignatures = hashTable {
    "Core$protect" => {
        hashTable {
            Domain => {Symbol},
            TypicalValue => Symbol,
            Exact => true
        }
    }
}

curatedPlainSignatureRecords = (name, sym) -> (
    packageName := packageForSymbol sym;
    key := if packageName =!= null then packageName | "$" | name else name;
    specs := curatedPlainSignatures#key ?? {};
    apply(specs, spec -> (
        rec := new MutableHashTable from methodRecord(
            toSequence prepend(name, spec#Domain),
            referenceKey packageName,
            valueReferenceKey spec#TypicalValue,
            "", "", {}, null
        );
        rec#Exact = spec#Exact;
        new HashTable from rec
    ))
)

plainFuncExtras = (name, value, sym, db, entriesByName) -> (
    h := helpForRecord(sym, name);
    rec := new MutableHashTable from {
        Kind => "function",
        TypicalValueField => plainTypicalValue value,
        DomainDescription => domainDescriptionFromHelp h,
        CodomainDescription => codomainDescriptionFromHelp h,
        Methods => {},
        Options => {},
        OptionPassing => plainOptionPassing value
    };
    -- A plain function is not method-overloadable, but `methods value` still
    -- reports its call signature(s) (static dispatch). One entry IS the function's
    -- signature; several reflect installed methods. We list them either way.
    methods := methodRecords(value, sym, db, entriesByName);
    if #methods == 0 then
        methods = curatedPlainSignatureRecords(name, sym);
    if #methods > 0 then
        rec#Methods = methods;
    options := plainOptionRecords(value, h);
    if #options > 0 then
        rec#Options = options;
    new HashTable from rec
)

extractPlainFunction = (name, sym, value, db, entriesByName) -> fillMissingFields(
    extractCommon(name, sym, value, db, entriesByName),
    plainFuncExtras(name, value, sym, db, entriesByName)
)
