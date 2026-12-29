import 'dart:convert';
import 'package:http/http.dart' as http;

class BookCoverService {
  // Addresses of the covers found, best match first
  static Future<List<String>> findCovers(String title, String author) async {
    final query = Uri.encodeComponent('$title $author');
    final url = Uri.parse(
        'https://openlibrary.org/search.json?q=$query&limit=30&fields=cover_i');

    final response = await http.get(
      url,
      headers: {'User-Agent': 'pooks_books/1.0 (personal reading journal app)'},
    );

    if (response.statusCode != 200) {
      throw Exception('API returned ${response.statusCode}: ${response.body}');
    }

    final docs = (jsonDecode(response.body)['docs'] as List?) ?? [];
    final ids = {
      for (final doc in docs)
        // Open Library marks a removed cover with a negative number
        if (doc['cover_i'] case final int id when id > 0) id,
    };
    return [
      for (final id in ids) 'https://covers.openlibrary.org/b/id/$id-M.jpg',
    ];
  }
}
