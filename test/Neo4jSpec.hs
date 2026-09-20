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
                      [ Property "serial_number" "Asset" PTString
                      , Property "firmware_ver" "Device" PTString
                      ]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          content = emitCypher reg
      content `shouldBe` 
        "// Nodes and Hierarchy\n\
        \MERGE (n:OntologyClass {name: 'Asset'})\n\
        \MERGE (n:OntologyClass {name: 'Device'})\n\
        \MERGE (p:OntologyClass {name: 'Asset'})\n\
        \MERGE (n)-[:SUBCLASS_OF]->(p)\n\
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
                      [ Property "temperature" "Refrigerator" PTInteger
                      , Property "safety_status" "Controller" PTBoolean
                      ]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          content = emitCypher reg
      content `shouldBe` 
        "// Nodes and Hierarchy\n\
        \MERGE (n:OntologyClass {name: 'Refrigerator'})\n\
        \MERGE (n:OntologyClass {name: 'Controller'})\n\
        \// Constraints\n\
        \CREATE CONSTRAINT IF NOT EXISTS FOR (n:Refrigerator) REQUIRE n.temperature IS NOT NULL;\n\
        \CREATE CONSTRAINT IF NOT EXISTS FOR (n:Controller) REQUIRE n.safety_status IS NOT NULL;\n\
        \// Axiom Validations\n\
        \// Axiom validation: Refrigerator temperature lt 5\n\
        \MATCH (n:Refrigerator) WHERE NOT (n.temperature < 5) RETURN elementId(n) AS invalid_node_id;\n"
      -- The Controller axiom has a conjunctive antecedent, (and (Controller c) (is_active)),
      -- so it constrains only *active* controllers. Emitting an audit over all :Controller
      -- nodes would flag every inactive one as invalid, so it is reported unmapped instead (#19).

    it "generates OntologyClass taxonomy nodes and modern elementId audits" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = [ForAll "d" (Implies (Predicate "Device" [Var "d"]) (Predicate "gt" [Var "connections", Constant "0"]))]
                  , properties = [Property "connections" "Device" PTInteger]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          content = emitCypher reg
      content `shouldContain` "MERGE (n:OntologyClass {name: 'Asset'})"
      content `shouldContain` "MERGE (n:OntologyClass {name: 'Device'})"
      content `shouldContain` "MERGE (p:OntologyClass {name: 'Asset'})"
      content `shouldContain` "MERGE (n)-[:SUBCLASS_OF]->(p)"
      content `shouldContain` "CREATE CONSTRAINT IF NOT EXISTS FOR (n:Device) REQUIRE n.connections IS NOT NULL;"
      content `shouldContain` "RETURN elementId(n) AS invalid_node_id;"

    it "escapes single quotes and backslashes in node names and string property values" $ do
      let reg = Registry
                  { concepts = [("User's Device", Nothing)]
                  , axioms = [ForAll "u" (Implies (Predicate "User's Device" [Var "u"]) (Predicate "eq" [Var "mode", Constant "it's fast"]))]
                  , properties = [Property "mode" "User's Device" PTString]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          content = emitCypher reg
      content `shouldContain` "MERGE (n:OntologyClass {name: 'User\\'s Device'})"
      content `shouldContain` "n.mode = 'it\\'s fast'"
