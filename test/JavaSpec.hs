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

    it "generates @Min and @Max annotations based on axioms" $ do
      let reg = Registry
                  { concepts = [("Refrigerator", Nothing)]
                  , axioms = 
                      [ ForAll "r" (Implies (Predicate "Refrigerator" [Var "r"]) (And (Predicate "gt" [Var "temperature", Constant "0"]) (Predicate "lt" [Var "temperature", Constant "5"])))
                      ]
                  , properties = 
                      [ Property "temperature" "Refrigerator" "Integer"
                      ]
                  }
          files = emitJava reg
      files `shouldBe` 
        [ ("Refrigerator", "package com.hivemq.generated;\nimport jakarta.validation.constraints.*;\n\npublic class Refrigerator {\n    @NotNull\n    @Min(1)\n    @Max(4)\n    private Integer temperature;\n}\n")
        ]

    it "handles non-integer bounds gracefully in Java Emitter" $ do
      let reg = Registry
                  { concepts = [("Refrigerator", Nothing)]
                  , axioms = 
                      [ ForAll "r" (Implies (Predicate "Refrigerator" [Var "r"]) 
                                     (And (Predicate "gt" [Var "temperature", Constant "abc"]) 
                                     (And (Predicate "lt" [Var "temperature", Constant "5.5"])
                                     (And (Predicate "gte" [Var "temperature", Constant "xyz"])
                                          (Predicate "lte" [Var "temperature", Constant "8.8"])))))
                      ]
                  , properties = 
                      [ Property "temperature" "Refrigerator" "Integer"
                      ]
                  }
          files = emitJava reg
      files `shouldBe` 
        [ ("Refrigerator", "package com.hivemq.generated;\nimport jakarta.validation.constraints.*;\n\npublic class Refrigerator {\n    @NotNull\n    private Integer temperature;\n}\n")
        ]

    it "emits a warning comment if subclass adds constraints to inherited property in Java Emitter" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = 
                      [ ForAll "d" (Implies (Predicate "Device" [Var "d"]) (Predicate "lt" [Var "serial_number", Constant "100"]))
                      ]
                  , properties = 
                      [ Property "serial_number" "Asset" "String"
                      , Property "firmware_ver" "Device" "String"
                      ]
                  }
          files = emitJava reg
      files `shouldBe` 
        [ ("Asset", "package com.hivemq.generated;\nimport jakarta.validation.constraints.*;\n\npublic class Asset {\n    @NotNull\n    private String serial_number;\n}\n")
        , ("Device", "package com.hivemq.generated;\nimport jakarta.validation.constraints.*;\n\npublic class Device extends Asset {\n    // Overridden inherited property with subclass constraints\n    @NotNull\n    @Max(99)\n    private String serial_number;\n    @NotNull\n    private String firmware_ver;\n}\n")
        ]



