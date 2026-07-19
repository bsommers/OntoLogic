# OntoLogic: The Static Linter

The static validation logic is located in [`src/Linter.hs`](file:///home/bill/src/grok/OntoLogic/src/Linter.hs). Its purpose is to catch invalid taxonomies and logical contradictions at compile-time before code is generated.

---

## 1. Circular Inheritance Check

To prevent circular dependencies like `A → B → A` or `Device → EdgeDevice → Device`, the linter uses a Depth-First Search (DFS) on the inheritance hierarchy DAG.

```haskell
checkCircularInheritance :: Map.Map Name (Maybe Name) -> [String]
checkCircularInheritance conceptMap = 
    concatMap (findCycle [] Set.empty) (Map.keys conceptMap)
  where
    findCycle path visited node
      | node `elem` path = ["Circular inheritance: " ++ show (node : path)]
      | Set.member node visited = []
      | otherwise = case Map.lookup node conceptMap of
          Nothing -> [] 
          Just Nothing -> [] 
          Just (Just parent) -> findCycle (node : path) (Set.insert node visited) parent
```

- **Algorithm**:
  1. For each concept in the registry, it traces its parent chain using `findCycle`.
  2. The `path` list tracks nodes visited in the current DFS path. If a node is visited that is already in `path`, a loop is detected and a cycle error is added to the list.
  3. The `visited` set tracks nodes already fully analyzed across previous traversals to avoid redundant checking.

---

## 2. Contradiction Check

The linter also attempts to identify contradictions in the axiom set:

```haskell
checkContradictoryAxioms :: [FOL] -> [String]
checkContradictoryAxioms [] = []
checkContradictoryAxioms (ax:axs) = 
    case ax of
        (And p (Not q)) | p == q -> ["Axiom contradiction: P and Not P."]
        _ -> checkContradictoryAxioms axs
```

- **Mechanism**: Iterates through the list of parsed axioms and performs a simple pattern match for `And p (Not q)` where `p` equals `q`.
- **Limitation**: This pattern match only catches the exact literal form `(and P (not P))` at the top level. Since most axioms in real-world scenarios are quantified (using `forall` or `exists`) and nested (using `implies`, `implies (and A B) C`), the current contradiction checking logic is extremely weak and will fail to detect almost all actual contradictions.
