module D2Spec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.D2 (emitD2)

spec :: Spec
spec = do
  describe "D2 Emitter" $ do
    it "emits D2 class shapes, inheritance, and properties" $ do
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
          diagram = emitD2 reg
      diagram `shouldContain` "Asset: { shape: class }"
      diagram `shouldContain` "Device: { shape: class }"
      diagram `shouldContain` "Device -> Asset"
      diagram `shouldContain` "Asset.serial_number: String"
      diagram `shouldContain` "Device.temperature: Integer"
