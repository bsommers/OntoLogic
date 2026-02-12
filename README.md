# OntoLogic

```text
  ______           __           __                      __            
 /      \         /  |         /  |                    /  |           
/$$$$$$  |_______ $$ |_ ______ $$ |  ______   ______  $$/   _______   
$$ |  $$ |/      \$$   /      \$$ | /      \ /      \ /  | /       |  
$$ |  $$ |$$$$$$  |$$ |$$$$$$  |$$ |/$$$$$$  /$$$$$$  |$$ |/$$$$$$/   
$$ |  $$ |$$ |  $$ |$$ |$$ |  $$ |$$ |$$ |  $$ |$$ |  $$ |$$ |$$ |    
$$ \__$$ |$$ |  $$ |$$ |$$ \__$$ |$$ |$$ \__$$ |$$ \__$$ |$$ |$$ \_____ 
$$    $$/ $$ |  $$ |$$ |$$    $$/ $$ |$$    $$/ $$    $$ |$$ |$$       |
 $$$$$$/  $$/   $$/ $$/  $$$$$$/  $$/  $$$$$$/   $$$$$$$ |$$/  $$$$$$$/ 
                                                    /  \__$$ |            
                                                    $$    $$/             
                                                     $$$$$$/              
```

## Logic as Code for the IoT Edge

OntoLogic is a formal logic transpiler for IoT ecosystems.

## Components

- **Haskell Compiler**: Parses .logic files and emits Pydantic, Java, Cypher, and OWL.
- **Linter**: Checks for circular inheritance and logical contradictions.
- **Integration**: Docker Compose stack with Neo4j.

## Usage

`stack run -- -i logic/fleet.logic -t java -o generated/`
