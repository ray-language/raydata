# raydata

Consultas sobre archivos CSV desde la línea de órdenes, escrito en
[raylang](https://github.com/ray-language/raylang): un dataframe pequeño con tipos inferidos,
expresiones, agrupados, ordenación, joins y salida en tabla, CSV, JSON o Markdown.

```
$ raydata sales.csv 'derive total = price * qty * (1 - coalesce(discount, 0) / 100)
                     | group city: sum(total), count(), mean(price) | sort -sum_total'
city          sum_total  count  mean_price
------------  ---------  -----  ----------
Santiago         595.65      3     99.4667
Madrid            348.3      3     99.4667
Buenos Aires     279.65      2     116.625
Lima            193.215      2      27.075
(4 rows)
```

```
raydata FILE [QUERY] [-f table|csv|json|md] [--schema] [--explain] [--files A,B]
```

`FILE` es un CSV con cabecera, o `-` para leer de stdin. `--schema` muestra el tipo inferido de cada
columna, sus nulos, valores distintos, mínimo y máximo (del resultado de la consulta, si hay una).
`--explain` muestra los pasos sin leer nada. `--files A,B` es para una consulta que escribe otro
(un modelo, en rayask): un `join` solo puede leer esos archivos (comparados por su ruta real) y
cualquier otro es un error al parsear, antes de leer nada.

## La consulta

Pasos separados por `|`:

| Paso | Qué hace |
|---|---|
| `where EXPR` | quedarse con las filas donde `EXPR` es verdadera |
| `select a, b` | esas columnas, en ese orden |
| `derive nombre = EXPR` | una columna nueva (o reemplazar una existente) |
| `group a, b: agg(col), …` | una fila por clave; `count()`, `count(col)`, `sum`, `mean`, `min`, `max`, `distinct`, `median` |
| `group: agg(col), …` | una fila para toda la tabla |
| `sort a, -b` | ascendente, o descendente con `-`; estable; los nulos primero (o al final si es descendente) |
| `limit N` | las primeras N filas |
| `distinct` | sin filas repetidas |
| `join ARCHIVO on col` / `left join ARCHIVO on col` | con otro CSV; las columnas repetidas reciben el sufijo `_2` |

**Expresiones**: columnas (entre comillas invertidas si el nombre tiene espacios), números,
`"texto"` o `'texto'`, `true`, `false`, `null`; `+ - * / %`; `== != < <= > >=`; `&& || !` (o
`and`, `or`, `not`); y las funciones `lower upper trim len abs round floor ceil coalesce contains
starts_with ends_with if int float text`.

Las expresiones siguen estas reglas:

- **Nulos, como en SQL**: un nulo en una operación o en una comparación de orden da nulo, y `where`
  lo trata como falso. `== null` y `coalesce` sirven para preguntar por ellos.
- **Dividir** da siempre un número decimal, y dividir entre cero da nulo.
- **Comparar tipos distintos** (`price > "10"`) es un error que dice qué valores chocaron.
- **Los nombres se comprueban al parsear**: una columna o función que no existe da error antes de
  leer ninguna fila, con la lista de las que hay.

## Tipos

Una columna es `int` si todas sus celdas son enteros, `float` si hay decimales, `bool` si son
`true`/`false`, y `text` en cualquier otro caso. Las celdas vacías son nulos. Los valores tienen un
orden total: nulo, booleanos, números (enteros y decimales comparados como números) y texto. Así
cualquier columna se ordena, y `2` y `2.0` caen en el mismo grupo.

## Cómo

```
src/main.ray     la línea de órdenes
src/value.ray    Value (enum) con impl Eq, Ord, Hash y Show; tipos inferidos
src/table.ray    Table, la carga desde CSV (std/csv) y el esquema
src/expr.ray     el lenguaje de expresiones: lexer, parser Pratt, evaluación
src/agg.ray      trait Agg y sus implementaciones, guardadas como dyn Agg
src/ops.ray      trait Step: cada paso es un tipo; la consulta es [dyn Step]
src/query.ray    el texto de la consulta → [dyn Step]
src/output.ray   tabla alineada, CSV, JSON (impl ToJson for Value) y Markdown
```

raydata existe para estirar **el lenguaje** más que la E/S. Usa:

- traits propios con varias implementaciones guardadas tras `dyn` (`Agg`, `Step`), incluido un
  `Result<dyn Agg, string>` que devuelve una fábrica;
- `impl Eq/Ord/Hash/Show` para un enum, que alimenta a `sort`, `sort_by`, `dict` y `set`;
- `impl ToJson` para un tipo propio;
- genéricos con bounds: `bucket<K: Hash + Eq, T>(xs: [T], key: fn(T) -> K)` agrupa por clave
  compuesta, por valor (join) o por fila entera (distinct);
- un alias de tipo (`type Row = [Value]`), `u64` para un hash que se desborda, y `std/csv`,
  `std/text`, `std/collections/dict` y `set`.

## Uso

```bash
make build         # ./raydata, binario nativo
make test          # 18 tests en la VM
make test-native   # los mismos, compilados
make demo          # unas consultas sobre examples/
```

## Rendimiento

Binario nativo de raylang 1.27.76 en un MacBook (Apple Silicon), CSV generado de 7 columnas
(`id,date,city,product,price,qty,discount`). Tiempo total de cada orden, con la carga incluida, y la
memoria máxima:

| | 100 000 filas (4,3 MB) | 1 000 000 filas (44 MB) |
|---|---:|---:|
| cargar (inferir y convertir; `limit 1`) | 0,16 s · 94 MB | 1,6 s · 884 MB |
| `derive` + `group city, product: median(…), count()` + `sort` | 0,27 s · 106 MB | 2,9 s · 919 MB |
| `sort city, -price` | 0,32 s | 4,2 s |
| `where qty >= 5 && price > 100` | 0,18 s | 1,8 s |

La memoria se va sobre todo en `csv.parse_csv`, que devuelve todas las celdas como `[[string]]`:
610 MB para el millón de filas, antes de convertirlas en valores. En la VM, 100 000 filas cargan en
2,0 s y la consulta de grupo tarda 4,5 s. Con raylang 1.27.65 las cifras eran parecidas o algo
peores: el millón de filas cargaba en 1,8 s, se ordenaba en 4,5 s y se filtraba en 2,0 s, y en la VM
la consulta de grupo tardaba 5,3 s.

## Estado

| Qué | Estado |
|---|---|
| Valores, expresiones, pasos, consultas y salidas | **18 tests** en VM y nativo (raylang 1.27.76) |
| Lectura | CSV en memoria; sin streaming |

Pendiente: leer el CSV en streaming (`csv.parser`/`feed`), fechas como tipo, `pivot`, y ventanas
(`rank`, acumulados).

## Hallazgos de dogfood

En `findings/` del directorio de las apps (`closed/2026-10/raydata-1.27.65.md`, y las re-mediciones
en `closed/2026-10/raydata-1.27.73.md` y `open/raydata-1.27.75.md`). Los cuatro primeros quedaron
arreglados en raylang 1.27.73, y raydata dejó los rodeos:

1. **#206 [B]** ✅ `==` y `!=` ignoraban `impl Eq` en enums y structs: `Value.Int(2) ==
   Value.Float(2.0)` daba `false`, y `assert_eq` lo ignoraba en nativo. raydata usaba `.eq()`;
   ahora `==`. `[a].contains(b)` sigue comparando la estructura, como dice la doc.
2. **#204 [B]** ✅ Un `match` sobre una tupla con variantes del enum del propio módulo dejaba de
   compilar cuando otro módulo lo importaba. Era el `impl Eq/Ord` natural de `Value`, que usaba
   `match` anidados; ahora es ese `match`.
3. **#203 [D]** ✅ `@derive(ToJson)` sin `from std/json import ToJson` daba «trait 'ToJson' not
   declared» en la línea 1. Ahora señala el `@derive` y dice qué importar.
4. **#205 [D]** ✅ `ray doc Ord` (y `Eq`, `Hash`, `Show`…) no encontraba los traits del preludio.
5. **#227 [D]** ✅ Con 1.27.73, `llms.txt` se contradecía sobre `==` en un `T: Eq`, y `ray doc Eq`
   seguía hablando de igualdad estructural. Corregido en 1.27.75.

Lo que salió bien: `dyn Trait` en arrays, en `Result` y como valor de retorno; los genéricos con
bounds y closures, iguales en VM y nativo a la primera; `impl Ord` para un enum usado por `sort` y
`sort_by`; `dict` y `set` con claves propias.
