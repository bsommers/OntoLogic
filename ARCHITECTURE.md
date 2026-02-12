# OntoLogic Architecture

## Pipeline
1. **Parser**: Megaparsec reads S-Expressions.
2. **IR**: Haskell Data Types (Registry, FOL).
3. **Linter**: Graph-based checks.
4. **Emitters**:
   - Java (Jakarta Validation)
   - Python (Pydantic)
   - Neo4j (Cypher)
   - OWL (RDF/XML)

## Diagram
`Logic -> Parse -> IR -> Lint -> Emit -> (Java/Python/Neo4j)`
