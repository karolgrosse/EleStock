/// Every path in the app, in one place.
///
/// Screens navigate with these (`context.push(Routes.item(id))`), never with
/// hand-written strings, so a renamed path changes in one file.
abstract final class Routes {
  static const login = '/login';

  static const inventory = '/items';
  static const newItem = '/items/new';
  static String item(String id) => '/items/${Uri.encodeComponent(id)}';
  static String editItem(String id) => '${item(id)}/edit';

  static const scan = '/scan';
  static const history = '/history';
  static const shopping = '/shopping';
  static const profile = '/profile';
}
