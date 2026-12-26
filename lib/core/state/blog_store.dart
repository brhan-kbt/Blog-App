import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:addis_tips/models/app_Setting.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/post.dart';
import '../../models/category.dart';
import '../config/api_config.dart';

// ------------------- Background parsing (runs in an isolate) -------------------
List _extractList(dynamic jsonBody) {
  if (jsonBody is Map && jsonBody['data'] is Map && jsonBody['data']['data'] is List) {
    return jsonBody['data']['data'] as List;
  }
  if (jsonBody is Map && jsonBody['data'] is List) return jsonBody['data'] as List;
  if (jsonBody is List) return jsonBody;
  return const [];
}

List<Post> _parsePosts(String body) {
  final parsed = _extractList(json.decode(body))
      .map((e) => Post.fromJson(Map<String, dynamic>.from(e)))
      .toList();
  // Sort once here instead of on every rebuild of the UI.
  parsed.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return parsed;
}

List<Category> _parseCategories(String body) {
  return _extractList(json.decode(body))
      .map((e) => Category.fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

class BlogStore extends GetxController {
  // One keep-alive connection for every API call instead of a new
  // TCP + TLS handshake per request.
  final http.Client _client = http.Client();
  static const _timeout = Duration(seconds: 15);

  final _box = GetStorage();
  static const _cacheKeyPosts = 'cache_posts_body';
  static const _cacheKeyCategories = 'cache_categories_body';

  final posts = <Post>[].obs;
  final categories = <Category>[].obs;
  final favorites = <int>{}.obs;
  final query = ''.obs;

  // loading states
  final isLoadingPosts = true.obs; // true until the first load settles
  final checkLoadingPosts = true.obs;
  final isLoadingCategories = true.obs;
  final isSearching = false.obs;
  final isLoadingPost = false.obs;
  final isLoadingSettings = false.obs;

  final settings = Rxn<AppSettings>();
  final adpExist = false.obs;

  // recent searches (persisted)
  final recentSearches = <String>[].obs;
  static const _prefsKeyRecent = 'recent_searches';
  static const _prefsKeyFavorites = 'favorite_posts'; // ✅ new key

  @override
  void onInit() {
    super.onInit();
    _loadRecentSearches();
    _loadFavorites(); // ✅ load favorites

    // Show the last downloaded content immediately, then refresh it.
    _hydrateFromCache().whenComplete(() {
      fetchPosts();
      fetchCategories();
    });
    loadSettings(); // load settings at startup
    fetchAppConfig();
  }

  @override
  void onClose() {
    _client.close();
    super.onClose();
  }

  Future<void> _hydrateFromCache() async {
    try {
      final postsBody = _box.read<String>(_cacheKeyPosts);
      final catsBody = _box.read<String>(_cacheKeyCategories);
      final results = await Future.wait([
        postsBody != null ? compute(_parsePosts, postsBody) : Future.value(<Post>[]),
        catsBody != null
            ? compute(_parseCategories, catsBody)
            : Future.value(<Category>[]),
      ]);
      final cachedPosts = results[0] as List<Post>;
      final cachedCats = results[1] as List<Category>; // ignore: unnecessary_cast
      if (posts.isEmpty && cachedPosts.isNotEmpty) {
        posts.assignAll(cachedPosts);
        isLoadingPosts.value = false;
      }
      if (categories.isEmpty && cachedCats.isNotEmpty) {
        categories.assignAll(cachedCats);
        isLoadingCategories.value = false;
      }
    } catch (e) {
      debugPrint("Error reading cached content: $e");
    }
  }

  List<Post> get filtered =>
      posts.where((p) => p.matches(query.value)).toList();

  List<Post> byCategory(int catId) =>
      filtered.where((p) => p.category.id == catId).toList();

  List<Post> get favoritePosts =>
      filtered.where((p) => favorites.contains(p.id)).toList();

  Future<void> loadSettings() async {
    try {
      isLoadingSettings.value = true;
      settings.value = await fetchSettings();
    } catch (e) {
      debugPrint("Error loading settings: $e");
    } finally {
      isLoadingSettings.value = false;
    }
  }

  Future<void> fetchAppConfig() async {
    try {
      final response = await _client
          .get(Uri.parse(ApiConfig.appConfig))
          .timeout(_timeout);
      if (response.statusCode == 200) {
        final jsonBody = jsonDecode(response.body);
        final data =
            (jsonBody is Map &&
                jsonBody.containsKey('data') &&
                jsonBody['data'] is Map)
            ? jsonBody['data']
            : jsonBody;
        adpExist.value =
            data['adp_exist'] == true ||
            data['adp_exist'] == 'true' ||
            data['adp_exist'] == 1;
      }
    } catch (e) {
      debugPrint("Error fetching app config: $e");
    }
  }

  static Future<AppSettings> fetchSettings() async {
    final response = await http
        .get(Uri.parse(ApiConfig.settings))
        .timeout(_timeout);

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return AppSettings.fromJson(json);
    } else {
      throw Exception("Failed to load settings");
    }
  }

  void toggleFavorite(int id) {
    if (favorites.contains(id)) {
      favorites.remove(id);
    } else {
      favorites.add(id);
    }
    _saveFavorites(); // ✅ persist whenever updated
  }

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final favList = prefs.getStringList(_prefsKeyFavorites) ?? [];
    favorites.addAll(favList.map(int.parse)); // convert back to int
  }

  Future<void> _saveFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _prefsKeyFavorites,
      favorites.map((id) => id.toString()).toList(),
    );
  }

  // ------------------- Recent searches -------------------
  Future<void> _loadRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    recentSearches.assignAll(prefs.getStringList(_prefsKeyRecent) ?? const []);
  }

  Future<void> _saveRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKeyRecent, recentSearches);
  }

  Future<void> addRecentSearch(String q) async {
    final t = q.trim();
    if (t.isEmpty) return;
    recentSearches.remove(t);
    recentSearches.insert(0, t);
    if (recentSearches.length > 10) recentSearches.removeLast();
    await _saveRecentSearches();
  }

  Future<void> removeRecentSearch(String q) async {
    recentSearches.remove(q);
    await _saveRecentSearches();
  }

  Future<void> clearRecentSearches() async {
    recentSearches.clear();
    await _saveRecentSearches();
  }

  Future<Map<String, dynamic>> fetchPostWithSuggested(int id) async {
    try {
      isLoadingPost.value = true;
      final resp = await _client
          .get(Uri.parse(ApiConfig.post(id)))
          .timeout(_timeout);

      if (resp.statusCode == 200) {
        final jsonBody = json.decode(resp.body);
        final data = jsonBody['data'];

        final post = Post.fromJson(Map<String, dynamic>.from(data['post']));
        final suggested = (data['suggested'] as List)
            .map((e) => Post.fromJson(Map<String, dynamic>.from(e)))
            .toList();

        debugPrint("Post: ${Uri.parse(ApiConfig.post(id))}");
        return {'post': post, 'suggested': suggested};
      }
    } catch (e) {
      debugPrint("Error fetching post: $e");
    } finally {
      isLoadingPost.value = false;
    }
    return {'post': null, 'suggested': []};
  }

  // ------------------- Networking -------------------
  Future<void> fetchPosts() async {
    // Only show the skeleton when there is nothing to show yet; otherwise
    // keep the current (cached) list on screen while refreshing.
    isLoadingPosts.value = posts.isEmpty;
    try {
      final resp = await _client
          .get(Uri.parse(ApiConfig.posts))
          .timeout(_timeout);
      debugPrint("Posts API response: ${resp.statusCode}");

      if (resp.statusCode == 200) {
        final parsed = await compute(_parsePosts, resp.body);
        posts.assignAll(parsed);
        _box.write(_cacheKeyPosts, resp.body);
      }
    } catch (e) {
      debugPrint("Error fetching posts: $e");
    } finally {
      isLoadingPosts.value = false;
    }
  }

  Future<void> fetchCategories() async {
    isLoadingCategories.value = categories.isEmpty;
    try {
      final resp = await _client
          .get(Uri.parse(ApiConfig.categories))
          .timeout(_timeout);
      if (resp.statusCode == 200) {
        final parsed = await compute(_parseCategories, resp.body);
        categories.assignAll(parsed);
        _box.write(_cacheKeyCategories, resp.body);
      }
    } catch (e) {
      debugPrint("Error fetching categories: $e");
    } finally {
      isLoadingCategories.value = false;
    }
  }

  Future<void> likePost(int postId) async {
    try {
      await _client
          .post(Uri.parse(ApiConfig.toggleLike(postId)))
          .timeout(_timeout);
      toggleFavorite(postId);
    } catch (e) {
      debugPrint("Error liking post: $e");
    }
  }

  Future<void> addView(int postId) async {
    try {
      await _client
          .post(Uri.parse(ApiConfig.addView(postId)))
          .timeout(_timeout);
    } catch (e) {
      debugPrint("Error adding view: $e");
    }
  }

  Future<List<Post>> searchPosts(String query) async {
    if (query.trim().isEmpty) return [];
    isSearching.value = true;

    try {
      final uri = Uri.parse(
        ApiConfig.searchPosts(query),
      ).replace(queryParameters: {'search': query.trim()});

      final resp = await _client.get(uri).timeout(_timeout);

      if (resp.statusCode == 200) {
        return compute(_parsePosts, resp.body);
      }
      return [];
    } catch (e, st) {
      debugPrint("Search error: $e");
      debugPrintStack(stackTrace: st);
      return [];
    } finally {
      isSearching.value = false;
    }
  }
}
