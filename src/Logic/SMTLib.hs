-- | Shared SMT-LIB2 primitive formatting helpers used by both the reasoning
--   core ('FOLTheory') and code-generation emitters ('Emitters.SMT').
module Logic.SMTLib
    ( smtNumeral
    , mapSmtType
    ) where

import Numeric (showFFloat)
import OntoLogic (PropertyType(..), Value(..), valueToString)

-- | SMT-LIB2 numeral: plain decimal notation, reals keep a fraction, negatives as (- n).
smtNumeral :: PropertyType -> Value -> String
smtNumeral pType val =
    let isReal = pType `elem` [PTFloat, PTDouble]
        (negative, body) = case val of
            VInt n    -> (n < 0, show (abs n) ++ (if isReal then ".0" else ""))
            VDouble d -> (d < 0, showFFloat Nothing (abs d) "")
            other     -> (False, valueToString other)
    in if negative then "(- " ++ body ++ ")" else body

-- | Map an OntoLogic 'PropertyType' to its SMT-LIB2 sort name.
mapSmtType :: PropertyType -> String
mapSmtType PTInteger    = "Int"
mapSmtType PTFloat      = "Real"
mapSmtType PTDouble     = "Real"
mapSmtType PTBoolean    = "Bool"
mapSmtType PTString     = "String"
mapSmtType (PTCustom _) = "Entity"
