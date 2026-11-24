#!/usr/bin/env python3
"""Extract DACH products from the Open Food Facts parquet dump (ODbL) to a local
parquet with only the columns build_off_pack.py needs. Streams the remote file
over HTTP range requests, so only the needed columns are transferred.

    python3 scripts/extract_off_dach.py /tmp/dach.parquet
"""
import duckdb, sys
out=sys.argv[1]
con=duckdb.connect()
con.sql("INSTALL httpfs; LOAD httpfs; SET threads=8;")
url="https://huggingface.co/datasets/openfoodfacts/product-database/resolve/main/food.parquet"
def nut(n): return f"list_extract(list_filter(nutriments, lambda x: x.name = '{n}'), 1)['100g']"
con.sql(f"""
COPY (
SELECT code,
  coalesce(list_extract(list_filter(product_name, lambda x: x.lang='de'),1)['text'],
           list_extract(list_filter(product_name, lambda x: x.lang='main'),1)['text'],
           list_extract(product_name,1)['text']) AS name,
  brands, quantity, serving_quantity, serving_size, lang,
  {nut('energy-kcal')} AS kcal, {nut('proteins')} AS protein, {nut('carbohydrates')} AS carbs,
  {nut('fat')} AS fat, {nut('sugars')} AS sugar, {nut('fiber')} AS fiber, {nut('salt')} AS salt,
  unique_scans_n, scans_n, completeness, popularity_key, countries_tags, categories_tags[1:6] AS cats,
  last_modified_t
FROM read_parquet('{url}')
WHERE (list_contains(countries_tags,'en:germany') OR list_contains(countries_tags,'en:austria') OR list_contains(countries_tags,'en:switzerland'))
  AND coalesce(obsolete,false)=false
) TO '{out}' (FORMAT parquet)
""")
print(con.sql(f"select count(*), count(kcal) from '{out}'").fetchall())
