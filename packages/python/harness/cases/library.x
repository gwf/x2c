/*  library.x -- x2c library calls for the Python differential row

    Each function is one library call. The row runs it beside the Python
    standard library function that documents the same result.
*/

#include "json.x"
#include "digest.x"
#include "encoding.x"
#include "url.x"

Var json_parse(String text) => Json.parse(text);
String json_write(Var value) => value.json();
/* 1 or 0 for a JSON boolean, and -1 for any other value. */
int json_truth(Var value) => Json.is_bool(value) ? Json.boolean(value) : -1;

String sha256(String text) => text.sha256();

String base64_encode(Block bytes) => bytes.base64_encode();
Block base64_decode(String text) => text.base64_decode_bytes();
String base64url_encode(Block bytes) => bytes.base64url_encode();
Block base64url_decode(String text) => text.base64url_decode_bytes();
String hex_encode(Block bytes) => bytes.hex_encode();
Block hex_decode(String text) => text.hex_decode_bytes();
String percent_encode(String text) => text.percent_encode();
String percent_decode(String text) => text.percent_decode();
int is_utf8(String text) => text.is_utf8();
int code_point_count(String text) => text.code_point_count();
String from_code_point(int point) => String.from_code_point(point);

Map url_parts(String text) {
  Url url = Url.parse(text);
  return {"scheme": url.scheme, "userinfo": url.userinfo, "host": url.host,
          "port": url.port, "path": url.path, "query": url.query,
          "fragment": url.fragment};
}
String url_text(String text) => Url.parse(text).str();
Map parse_query(String query) => Url.parse_query(query);
String format_query(Map fields) => Url.format_query(fields);
