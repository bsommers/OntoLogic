# OntoLogic: Parsing Pipeline & AST

OntoLogic converts logic defined in Lisp-style S-expressions into a structured First-Order Logic AST and a unified Registry.

---

## 1. Intermediate Representation (AST)

Defined in [`src/OntoLogic.hs`](file:///home/bill/src/grok/OntoLogic/src/OntoLogic.hs), the AST represents First-Order Logic constructs:

```haskell
type Name = String

data FOL = Predicate Name [Term]   -- P(x, y...)
         | And FOL FOL             -- P ∧ Q
         | Or FOL FOL              -- P ∨ Q
         | Not FOL                 -- ¬P
         | Implies FOL FOL         -- P → Q
         | Iff FOL FOL             -- P ↔ Q
         | ForAll Name FOL         -- ∀x. P
         | Exists Name FOL         -- ∃x. P
         deriving (Show, Eq, Generic)

data Term = Var Name               -- Variables (e.g. x, r)
          | Constant String        -- Constants/Literals (e.g. 5, "hello")
          deriving (Show, Eq, Generic)
```

The system stores the compiled taxonomy inside a `Registry`:

```haskell
data Registry = Registry 
    { concepts   :: [(Name, Maybe Name)] -- List of (ConceptName, OptionalParent)
    , axioms     :: [FOL]                -- Parsed logical axioms
    , properties :: [Property]           -- Property constraints
    } deriving (Show, Generic)

data Property = Property 
    { propName  :: Name                  -- Property name (e.g., temperature)
    , domain    :: Name                  -- Concept domain (e.g., Machine)
    , rangeType :: String                -- Type (e.g., Integer, Boolean, String)
    } deriving (Show, Generic)
```

---

## 2. Parser Logic (`Parser.hs`)

The parser is implemented in [`src/Parser.hs`](file:///home/bill/src/grok/OntoLogic/src/Parser.hs) using the **Megaparsec** library. 

### S-Expression Grammar

The parser processes three main constructs in `.logic` files:
1. **Concepts**: Defined via `(def-concept <name> [<parent>])`.
   - Example: `(def-concept Device Asset)`
2. **Properties**: Defined via `(def-property <name> <domain> <range>)`.
   - Example: `(def-property temperature Machine Integer)`
3. **Axioms**: Any other S-expression parsed directly into `FOL`.
   - Example: `(forall (r) (implies (Refrigerator r) (lt temperature 5)))`

### Megaparsec Parsers

- `parseRegistry`: Entry point; parses multiple items wrapped in parentheses and folds them into an `emptyRegistry`.
- `parseItem`: Parses a single item enclosed in parentheses, trying concepts, properties, and fallback to FOL axioms.
- `parseFOL`: Recursively parses logic operators:
  - `forall`: `(forall (var) (body))`
  - `exists`: `(exists (var) (body))`
  - `implies`: `(implies p q)`
  - `iff`: `(iff p q)`
  - `and`: `(and p q)`
  - `or`: `(or p q)`
  - `not`: `(not p)`
  - Predicates: `(predicate_name term1 term2 ...)`
- `parseTerm`: Parses string literals, floats, integers, or variables.
