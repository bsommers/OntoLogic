module MermaidSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Mermaid (emitMermaid)

spec :: Spec
spec = do
  describe "Mermaid Emitter" $ do
    it "emits class diagram header and concept classes" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = []
                  , properties =
                      [ Property "serial_number" "Asset" PTString
                      , Property "temperature" "Device" PTInteger
                      ]
                  , relations = []
                  , imports = []
                  , namespaces = []
                  }
          diagram = emitMermaid reg
      diagram `shouldContain` "classDiagram\n"
      diagram `shouldContain` "class Asset\n"
      diagram `shouldContain` "class Device\n"
      diagram `shouldContain` "Asset <|-- Device\n"
      diagram `shouldContain` "Asset : +String serial_number\n"
      diagram `shouldContain` "Device : +Integer temperature\n"
