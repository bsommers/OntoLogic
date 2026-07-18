module JavaSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Java (emitJava)

spec :: Spec
spec = do
  describe "Java Emitter" $ do
    it "generates separate files for each concept" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = []
                  , properties = 
                      [ Property "serial_number" "Asset" "String"
                      , Property "firmware_ver" "Device" "String"
                      ]
                  }
          files = emitJava reg
      files `shouldBe` 
        [ ("Asset", "package com.hivemq.generated;\nimport jakarta.validation.constraints.*;\n\npublic class Asset {\n    @NotNull\n    private String serial_number;\n}\n")
        , ("Device", "package com.hivemq.generated;\nimport jakarta.validation.constraints.*;\n\npublic class Device extends Asset {\n    @NotNull\n    private String firmware_ver;\n}\n")
        ]
