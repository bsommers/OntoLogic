module OpenApiSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.OpenApi (emitOpenApi)

spec :: Spec
spec = describe "OpenAPI 3.1 Emitter" $ do
    it "generates OpenAPI 3.1 document structure with info and components/schemas" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing)]
                , properties = [Property "speed" "Vehicle" PTInteger]
                , axioms = [ForAll "v" (Implies (Predicate "Vehicle" [Var "v"])
                                               (And (Predicate "gte" [Var "speed", Constant "0"])
                                                    (Predicate "lte" [Var "speed", Constant "120"])))]
                , relations = []
                , namespaces = []
                , imports = []
                }
            yamlDoc = emitOpenApi reg
        yamlDoc `shouldContain` "openapi: 3.1.0"
        yamlDoc `shouldContain` "title: OntoLogic Compiled API Specification"
        yamlDoc `shouldContain` "components:"
        yamlDoc `shouldContain` "  schemas:"
        yamlDoc `shouldContain` "    Vehicle:"
        yamlDoc `shouldContain` "      type: object"
        yamlDoc `shouldContain` "      title: Vehicle"
        yamlDoc `shouldContain` "      properties:"
        yamlDoc `shouldContain` "        speed:"
        yamlDoc `shouldContain` "          type: integer"
        yamlDoc `shouldContain` "          minimum: 0"
        yamlDoc `shouldContain` "          maximum: 120"

    it "handles inheritance using allOf and $ref" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing), ("Car", Just "Vehicle")]
                , properties = [ Property "speed" "Vehicle" PTInteger
                               , Property "doors" "Car" PTInteger
                               ]
                , axioms = [ ForAll "v" (Implies (Predicate "Vehicle" [Var "v"]) (Predicate "gte" [Var "speed", Constant "0"]))
                           , ForAll "c" (Implies (Predicate "Car" [Var "c"]) (Predicate "gte" [Var "doors", Constant "2"]))
                           ]
                , relations = []
                , namespaces = []
                , imports = []
                }
            yamlDoc = emitOpenApi reg
        yamlDoc `shouldContain` "    Car:"
        yamlDoc `shouldContain` "      allOf:"
        yamlDoc `shouldContain` "        - $ref: '#/components/schemas/Vehicle'"
        yamlDoc `shouldContain` "        doors:"
        yamlDoc `shouldContain` "          minimum: 2"

    it "maps numeric bounds (gt, lt, eq) and float types" $ do
        let reg = Registry
                { concepts = [("Sensor", Nothing)]
                , properties = [Property "voltage" "Sensor" PTDouble]
                , axioms = [ForAll "s" (Implies (Predicate "Sensor" [Var "s"])
                                               (And (Predicate "gt" [Var "voltage", Constant "0.5"])
                                                    (Predicate "lt" [Var "voltage", Constant "5.0"])))]
                , relations = []
                , namespaces = []
                , imports = []
                }
            yamlDoc = emitOpenApi reg
        yamlDoc `shouldContain` "    Sensor:"
        yamlDoc `shouldContain` "        voltage:"
        yamlDoc `shouldContain` "          type: number"
        yamlDoc `shouldContain` "          exclusiveMinimum: 0.5"
        yamlDoc `shouldContain` "          exclusiveMaximum: 5.0"
