module GoSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Go (emitGo)
import System.Process (readProcessWithExitCode)
import System.Exit (ExitCode(..))
import System.Directory (removeFile, doesFileExist)

spec :: Spec
spec = describe "Go Emitter" $ do
    it "generates basic Go struct with exported fields and JSON tags" $ do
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
            goCode = emitGo reg
        goCode `shouldContain` "package models"
        goCode `shouldContain` "type Vehicle struct {"
        goCode `shouldContain` "Speed int64 `json:\"speed,omitempty\"`"
        goCode `shouldContain` "func (m *Vehicle) Validate() []string"
        goCode `shouldContain` "m.Speed < 0"
        goCode `shouldContain` "m.Speed > 120"

    it "handles inheritance via struct embedding" $ do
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
            goCode = emitGo reg
        goCode `shouldContain` "type Car struct {"
        goCode `shouldContain` "Vehicle"
        goCode `shouldContain` "Doors int64 `json:\"doors,omitempty\"`"
        goCode `shouldContain` "m.Vehicle.Validate()"

    it "emitted Go code passes go vet" $ do
        let reg = Registry
                { concepts = [("Sensor", Nothing), ("TemperatureSensor", Just "Sensor")]
                , properties = [ Property "reading" "Sensor" PTDouble
                               , Property "calibrationId" "TemperatureSensor" PTString
                               ]
                , axioms = [ForAll "s" (Implies (Predicate "Sensor" [Var "s"])
                                               (And (Predicate "gt" [Var "reading", Constant "-50.0"])
                                                    (Predicate "lt" [Var "reading", Constant "150.0"])))]
                , relations = []
                , namespaces = []
                , imports = []
                }
            goCode = emitGo reg
            tempFile = "/tmp/ontologic_test_model.go"
        writeFile tempFile goCode
        (exitCode, _, stderr) <- readProcessWithExitCode "go" ["vet", tempFile] ""
        exitCode `shouldBe` ExitSuccess
        stderr `shouldBe` ""
        
        -- Cleanup
        fExists <- doesFileExist tempFile
        if fExists then removeFile tempFile else return ()
