module Neo4jSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Neo4j (emitCypher)

spec :: Spec
spec = do
  describe "Neo4j Emitter" $ do
    it "generates basic Cypher nodes and subclasses" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = []
                  , properties = 
                      [ Property "serial_number" "Asset" "String"
                      , Property "firmware_ver" "Device" "String"
                      ]
                  }
          content = emitCypher reg
      content `shouldBe` 
        "// Nodes and Hierarchy\n\
        \MERGE (n:Asset {name: 'Asset'})\n\
        \MERGE (n:Device {name: 'Device'})\n\
        \MERGE (n)-[:SUBCLASS_OF]->(:Asset {name: 'Asset'})\n\
        \// Constraints\n\
        \CREATE CONSTRAINT IF NOT EXISTS FOR (n:Asset) REQUIRE n.serial_number IS NOT NULL;\n\
        \CREATE CONSTRAINT IF NOT EXISTS FOR (n:Device) REQUIRE n.firmware_ver IS NOT NULL;\n"

    it "generates Cypher audit checks based on axioms" $ do
      let reg = Registry
                  { concepts = [("Refrigerator", Nothing), ("Controller", Nothing)]
                  , axioms = 
                      [ ForAll "r" (Implies (Predicate "Refrigerator" [Var "r"]) (Predicate "lt" [Var "temperature", Constant "5"]))
                      , ForAll "c" (Implies (And (Predicate "Controller" [Var "c"]) (Predicate "is_active" [])) (Predicate "eq" [Var "safety_status", Constant "False"]))
                      ]
                  , properties = 
                      [ Property "temperature" "Refrigerator" "Integer"
                      , Property "safety_status" "Controller" "Boolean"
                      ]
                  }
          content = emitCypher reg
      content `shouldBe` 
        "// Nodes and Hierarchy\n\
        \MERGE (n:Refrigerator {name: 'Refrigerator'})\n\
        \MERGE (n:Controller {name: 'Controller'})\n\
        \// Constraints\n\
        \CREATE CONSTRAINT IF NOT EXISTS FOR (n:Refrigerator) REQUIRE n.temperature IS NOT NULL;\n\
        \CREATE CONSTRAINT IF NOT EXISTS FOR (n:Controller) REQUIRE n.safety_status IS NOT NULL;\n\
        \// Axiom Validations\n\
        \// Axiom validation: Refrigerator temperature lt 5\n\
        \MATCH (n:Refrigerator) WHERE NOT (n.temperature < 5) RETURN id(n) AS invalid_node_id;\n\
        \// Axiom validation: Controller safety_status eq False\n\
        \MATCH (n:Controller) WHERE NOT (n.safety_status = false) RETURN id(n) AS invalid_node_id;\n"
