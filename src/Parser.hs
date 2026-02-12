{-# LANGUAGE OverloadedStrings #-}
module Parser where

import Text.Megaparsec
import Text.Megaparsec.Char
import qualified Text.Megaparsec.Char.Lexer as L
import Data.Text (Text)
import qualified Data.Text as T
import Data.Void
import OntoLogic

type Parser = Parsec Void Text

sc :: Parser ()
sc = L.space space1 (L.skipLineComment ";") empty

lexeme :: Parser a -> Parser a
lexeme = L.lexeme sc

symbol :: Text -> Parser Text
symbol = L.symbol sc

parens :: Parser a -> Parser a
parens = between (symbol "(") (symbol ")")

-- | Main Parser Entry
parseRegistry :: Parser Registry
parseRegistry = do
    sc
    items <- many parseItem
    eof
    return $ foldr addItem emptyRegistry items

data Item = IConcept Name (Maybe Name)
          | IProperty Property
          | IAxiom FOL

parseItem :: Parser Item
parseItem = parens (
        (try parseDefConcept) <|>
        (try parseDefProperty) <|>
        (IAxiom <$> parseFOL)
    )

parseDefConcept :: Parser Item
parseDefConcept = do
    _ <- symbol "def-concept"
    name <- identifier
    parent <- optional identifier
    return $ IConcept name parent

parseDefProperty :: Parser Item
parseDefProperty = do
    _ <- symbol "def-property"
    name <- identifier
    domain <- identifier
    range <- identifier
    return $ IProperty (Property name domain range)

parseFOL :: Parser FOL
parseFOL = 
    (try parseForAll) <|>
    (try parseExists) <|>
    (try parseImplies) <|>
    (try parseIff) <|>
    (try parseAnd) <|>
    (try parseOr) <|>
    (try parseNot) <|>
    parsePredicate

parseForAll :: Parser FOL
parseForAll = do
    _ <- symbol "forall"
    var <- parens identifier
    body <- parseFOL
    return $ ForAll var body

parseExists :: Parser FOL
parseExists = do
    _ <- symbol "exists"
    var <- parens identifier
    body <- parseFOL
    return $ Exists var body

parseImplies :: Parser FOL
parseImplies = do
    _ <- symbol "implies"
    p <- parseFOL
    q <- parseFOL
    return $ Implies p q

parseIff :: Parser FOL
parseIff = do
    _ <- symbol "iff"
    p <- parseFOL
    q <- parseFOL
    return $ Iff p q

parseAnd :: Parser FOL
parseAnd = do
    _ <- symbol "and"
    p <- parseFOL
    q <- parseFOL
    return $ And p q

parseOr :: Parser FOL
parseOr = do
    _ <- symbol "or"
    p <- parseFOL
    q <- parseFOL
    return $ Or p q

parseNot :: Parser FOL
parseNot = do
    _ <- symbol "not"
    p <- parseFOL
    return $ Not p

parsePredicate :: Parser FOL
parsePredicate = do
    op <- identifier
    args <- many parseTerm
    return $ Predicate op args

parseTerm :: Parser Term
parseTerm = (Constant <$> try stringLiteral) <|> (Var <$> identifier)

identifier :: Parser String
identifier = lexeme ((:) <$> letterChar <*> many alphaNumChar)

stringLiteral :: Parser String
stringLiteral = char '"' >> manyTill L.charLiteral (char '"')

emptyRegistry :: Registry
emptyRegistry = Registry [] [] []

addItem :: Item -> Registry -> Registry
addItem (IConcept n p) r = r { concepts = (n, p) : concepts r }
addItem (IProperty p) r = r { properties = p : properties r }
addItem (IAxiom a) r = r { axioms = a : axioms r }
