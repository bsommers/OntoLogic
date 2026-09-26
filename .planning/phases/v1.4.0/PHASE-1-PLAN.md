# Phase 1 Plan: Formal Logic Foundations & AST Sub-Node Source Tracking

- **Milestone**: v1.4.0
- **Phase**: 1
- **Phase Lead**: Antigravity Engine
- **Status**: Active (Core Complete; Sub-Node SourcePos in Progress)

---

## 1. Objectives

1. Modernize core First-Order Logic AST to support full first-order logic with equality ($\mathcal{L}_{\text{FOL}}^{=}$).
2. Enable truth constants ($\top, \bot$), first-class equality ($t_1 = t_2, t_1 \neq t_2$), compound function terms ($f(t_1, \ldots, t_n)$), and typed quantifiers ($\forall x:S.\, \phi, \exists x:S.\, \phi$).
3. Preserve precise 1-based source coordinates (`posFile`, `posLine`, `posCol`) down to AST sub-nodes and terms, enabling pinpoint compiler errors and IDE diagnostics.

---

## 2. Work Items

### Task 1.1: Core AST Terms & Connectives [COMPLETED]
- Extended `data FOL` with `Top`, `Bottom`, `Eq Term Term`, `TypedForAll Name Name FOL`, `TypedExists Name Name FOL`.
- Extended `data Term` with `Apply Name [Term]`.
- Extended `RelationDef` with `relSignature :: [Name]` and preserved `pattern Relation`.

### Task 1.2: Parser S-Expression Grammars [COMPLETED]
- Parsed `(= t1 t2)`, `(!= t1 t2)`, `(eq t1 t2)`, `(ne t1 t2)`.
- Parsed `top`, `true`, `bottom`, `false`.
- Parsed `(forall ((x Sort)) ...)` and `(exists ((x Sort)) ...)`.
- Parsed `(fn t1 t2 ...)`.
- Parsed multi-arity `def-relation` ($n \ge 2$).

### Task 1.3: Recursive AST `SourcePos` Retention [PENDING]
- **Current Limitation**: `SourceTable` records source positions only for top-level definitions (`concept:C`, `property:P`, `axiom:A`). If an inner predicate or sub-formula contains a syntax or type contradiction, diagnostics point to the entire axiom rather than the exact offending token.
- **Specification**:
  1. Add source position annotation wrapper:
     ```haskell
     data Located a = Located
         { locPos  :: SourcePos
         , locNode :: a
         } deriving (Show, Eq, Generic)
     ```
  2. Provide type alias or annotated AST:
     ```haskell
     data AnnotatedFOL = AnnotatedFOL SourcePos FOL
     ```
  3. Capture position in `parseFOL` and `parseTerm` via Megaparsec `getSourcePos`.
  4. Feed sub-node source locations into `Linter.hs` and `LSP.hs`.

---

## 3. Verification & Acceptance Criteria

1. `stack test --ghc-options="-Wall -Werror"` passes with 0 warnings and 0 failures.
2. Unit tests verify sub-node coordinate extraction for nested formulas:
   - Line and column point directly to the contradiction sub-formula inside a multi-line `(forall ... (implies ... (and ...)))` block.
