module PythonSpec (spec) where

import Test.Hspec
import OntoLogic
import Emitters.Python (emitPython)

spec :: Spec
spec = do
  describe "Python Emitter" $ do
    it "generates Pydantic classes with fields" $ do
      let reg = Registry
                  { concepts = [("Asset", Nothing), ("Device", Just "Asset")]
                  , axioms = []
                  , properties = 
                      [ Property "serial_number" "Asset" "String"
                      , Property "firmware_ver" "Device" "String"
                      ]
                  }
          content = emitPython reg
      content `shouldBe` 
        "from pydantic import BaseModel, Field\n\
        \from typing import Optional, List\n\n\
        \class Asset(BaseModel):\n\
        \    serial_number: str\n\
        \    pass\n\n\
        \class Device(Asset):\n\
        \    firmware_ver: str\n\
        \    pass\n\n"

    it "generates Pydantic Field range arguments based on axioms" $ do
      let reg = Registry
                  { concepts = [("Refrigerator", Nothing)]
                  , axioms = 
                      [ ForAll "r" (Implies (Predicate "Refrigerator" [Var "r"]) (And (Predicate "gt" [Var "temperature", Constant "0"]) (Predicate "lt" [Var "temperature", Constant "5"])))
                      ]
                  , properties = 
                      [ Property "temperature" "Refrigerator" "Integer"
                      ]
                  }
          content = emitPython reg
      content `shouldBe` 
        "from pydantic import BaseModel, Field\n\
        \from typing import Optional, List\n\n\
        \class Refrigerator(BaseModel):\n\
        \    temperature: int = Field(gt=0, lt=5)\n\
        \    pass\n\n"

    it "ignores range arguments for non-Integer properties and non-numeric bounds" $ do
      let reg = Registry
                  { concepts = [("Robot", Nothing)]
                  , axioms = 
                      [ ForAll "r" (Implies (Predicate "Robot" [Var "r"])
                                     (And (Predicate "gt" [Var "active_level", Constant "5"])
                                     (And (Predicate "lt" [Var "name", Constant "100"])
                                          (Predicate "gt" [Var "active_level", Constant "abc"]))))
                      ]
                  , properties = 
                      [ Property "active_level" "Robot" "Integer"
                      , Property "name" "Robot" "String"
                      ]
                  }
          content = emitPython reg
      content `shouldBe` 
        "from pydantic import BaseModel, Field\n\
        \from typing import Optional, List\n\n\
        \class Robot(BaseModel):\n\
        \    active_level: int = Field(gt=5)\n\
        \    name: str\n\
        \    pass\n\n"

    it "emits a warning comment if subclass adds constraints to inherited property in Python Emitter" $ do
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
          content = emitPython reg
      content `shouldBe` 
        "from pydantic import BaseModel, Field\n\
        \from typing import Optional, List\n\n\
        \class Asset(BaseModel):\n\
        \    serial_number: str\n\
        \    pass\n\n\
        \class Device(Asset):\n\
        \    # Warning: Inherited property 'serial_number' has local constraints in subclass Device\n\
        \    firmware_ver: str\n\
        \    pass\n\n"
