
-- ---------------------------------------------------------------------------
-- Type-hierarchy pass. A type's parent and ancestors are read off the type
-- itself; its subtypes are the types whose parent it is, so the parent map is
-- inverted over every name extracted. The table is keyed by the parent type
-- value, not its name: Complexes and SRdeformations each define a `Complex`,
-- and only SRdeformations' has the subtype CoComplex.
-- ---------------------------------------------------------------------------

buildSubtypes = (names, runtimeDict) -> (
    childrenOf := new MutableHashTable;
    scan(names, name -> (
        sym := symbolForName(runtimeDict, name);
        val := if sym =!= null then valueForSymbol sym;
        if val =!= valueFailed and instance(val, Type) then
            childrenOf#(parent val) = append(childrenOf#(parent val) ?? {}, val)));
    childrenOf)

-- ---------------------------------------------------------------------------
-- TypeReference extension. v2 fields are `parent`, `ancestors`,
-- `subtypes`, `instances`, plus `constructors` and `common_operations`,
-- which are populated by the cross-reference pass after extraction.
--
-- `ancestors` excludes the type itself and its immediate parent, the first
-- two entries of M2's `ancestors`; the schema gives those their own fields.
-- Parent, ancestors and subtypes are types, so their keys are qualified by
-- package. `instances` is the set of global symbols whose runtime value is an
-- instance of T (or any subtype), by name.
-- ---------------------------------------------------------------------------

typeExtras = (value, childrenOf) -> new MutableHashTable from {
    Kind => "type",
    Parent => valueReferenceKey parent value,
    Ancestors => apply(drop(ancestors value, 2), valueReferenceKey),
    Subtypes => sort unique apply(childrenOf#value ?? {}, valueReferenceKey),
    Instances => apply(sort unique stringList keys instances value, referenceKey),
    Constructors => {},
    CommonOperations => {}
}

extractType = (name, sym, value, db, entriesByName, childrenOf) -> fillMissingFields(
    extractCommon(name, sym, value, db, entriesByName),
    typeExtras(value, childrenOf)
)
