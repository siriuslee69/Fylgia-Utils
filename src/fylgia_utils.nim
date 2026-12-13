# ==================================================
# | Fylgia Utils Root Module                      |
# |------------------------------------------------|
# | Aggregates utility modules (no app backend). |
# ==================================================

const FylgiaUtilsVersion* = "0.1.0"

import protocols/io/byte_utils
import protocols/io/cli_words
import protocols/io/base64_utils
import protocols/io/config_io
import protocols/io/json_utils
import protocols/time/time_utils
import protocols/identity/id_utils
import protocols/validation/text_validation
import protocols/text_query/types as text_query_types
import protocols/text_query/ops
import protocols/validation/text_profiles
import protocols/validation/limit_defaults
import protocols/containers/circ_seq
import protocols/containers/answer
import protocols/math/vector_space
import protocols/threads/auto_thread
import protocols/intake/address
import protocols/intake/bounded
import protocols/intake/who
import protocols/intake/admitted
import protocols/hidden/sidestreams
import protocols/hidden/stego
import protocols/hidden/relay

export byte_utils
export cli_words
export base64_utils
export config_io
export json_utils
export time_utils
export id_utils
export text_validation
export text_query_types
export ops
export text_profiles
export limit_defaults
export circ_seq
export answer
export vector_space
export auto_thread
export address
export bounded
export who
export admitted
export sidestreams
export stego
export relay
