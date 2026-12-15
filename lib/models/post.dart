import 'package:intl/intl.dart';
import 'package:addis_tips/models/user_ref.dart';
import 'category.dart';

class Post {
  final int id;
  final String title;
  final String? subtitle;
  final String body;
  final String? slug;
  final String? image;
  final int views;
  final int likes;
  final String? link;
  final DateTime createdAt;
  final Category category;
  final UserRef user;

  const Post({
    required this.id,
    required this.title,
    this.subtitle,
    required this.body,
    this.slug,
    this.image,
    this.link,
    required this.views,
    required this.likes,
    required this.createdAt,
    required this.category,
    required this.user,
  });

  factory Post.fromJson(Map<String, dynamic> json) {
    return Post(
      id: json['id'] as int,
      title: json['title'] ?? '',
      subtitle: json['subtitle'],
      body: json['body'] ?? '',
      slug: json['slug'],
      image: json['image'],
      link: json['link'],
      views: json['views'] ?? 0,
      likes: json['likes'] ?? 0,
      createdAt: DateTime.parse(json['created_at']),
      category: Category.fromJson(json['category'] ?? {}),
      user: UserRef.fromJson(json['user'] ?? {}),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'subtitle': subtitle,
      'body': body,
      'slug': slug,
      'image': image,
      'link': link,
      'views': views,
      'likes': likes,
      'created_at': createdAt.toIso8601String(),
      'category': category.toJson(),
      'user': user.toJson(),
    };
  }

  static final _dateFormat = DateFormat.yMMMMd();
  String get prettyDate => _dateFormat.format(createdAt);

  String get viewsStr =>
      views >= 1000 ? "${(views / 1000).toStringAsFixed(1)}K" : "$views";

  // Lower-cased search text, computed once per post (the HTML body can be
  // large, and filtering runs on every keystroke).
  static final _searchText = Expando<String>();

  String get _haystack => _searchText[this] ??= [
    title,
    subtitle ?? '',
    body,
    category.name,
    user.name,
  ].join('\n').toLowerCase();

  bool matches(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return true;
    return _haystack.contains(s);
  }
}
