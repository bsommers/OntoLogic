module GraphQLSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.GraphQL (emitGraphQL)

spec :: Spec
spec = describe "GraphQL SDL Emitter" $ do
    it "generates GraphQL types, field mappings, and Query root" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing)]
                , properties = [ Property "speed" "Vehicle" PTInteger
                               , Property "name" "Vehicle" PTString
                               , Property "isActive" "Vehicle" PTBoolean
                               ]
                , axioms = []
                , relations = []
                , namespaces = []
                , imports = []
                }
            sdl = emitGraphQL reg
        sdl `shouldContain` "type Vehicle {"
        sdl `shouldContain` "  speed: Int!"
        sdl `shouldContain` "  name: String!"
        sdl `shouldContain` "  isActive: Boolean!"
        sdl `shouldContain` "type Query {"
        sdl `shouldContain` "  vehicles: [Vehicle!]!"

    it "flattens inherited properties into child GraphQL type" $ do
        let reg = Registry
                { concepts = [("Vehicle", Nothing), ("Car", Just "Vehicle")]
                , properties = [ Property "speed" "Vehicle" PTInteger
                               , Property "doors" "Car" PTInteger
                               ]
                , axioms = []
                , relations = []
                , namespaces = []
                , imports = []
                }
            sdl = emitGraphQL reg
        sdl `shouldContain` "type Car {"
        sdl `shouldContain` "  doors: Int!"
        sdl `shouldContain` "  speed: Int!"
        sdl `shouldContain` "  cars: [Car!]!"
        sdl `shouldContain` "  vehicles: [Vehicle!]!"

    it "handles custom object property types" $ do
        let reg = Registry
                { concepts = [("Driver", Nothing), ("Car", Nothing)]
                , properties = [ Property "driver" "Car" (PTCustom "Driver") ]
                , axioms = []
                , relations = []
                , namespaces = []
                , imports = []
                }
            sdl = emitGraphQL reg
        sdl `shouldContain` "type Car {"
        sdl `shouldContain` "  driver: Driver"
