# OntoLogic

OntoLogic is a formal logic transpiler for IoT ecosystems.

## Components
- **Haskell Compiler**: Parses .logic files and emits Pydantic, Java, Cypher, and OWL.
- **Linter**: Checks for circular inheritance and logical contradictions.
- **Integration**: Docker Compose stack with Neo4j.

## Usage
`stack run -- -i logic/fleet.logic -t java -o generated/`
