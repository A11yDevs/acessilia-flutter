import 'package:material_ui/material_ui.dart';
import 'package:rfw/rfw.dart';

/// Custom local widgets providing first-class [Semantics] and accessibility
/// support for Remote Flutter Widgets (RFW).
LocalWidgetLibrary createAcessiliaAccessibilityWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    'AccessibleSemantics': (BuildContext context, DataSource source) {
      return Semantics(
        label: source.v<String>(<Object>['label']),
        hint: source.v<String>(<Object>['hint']),
        header: source.v<bool>(<Object>['isHeader']) ?? false,
        button: source.v<bool>(<Object>['isButton']) ?? false,
        container: true,
        child: source.child(<Object>['child']),
      );
    },
    'SemanticHeader': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      return Semantics(
        header: true,
        child: Text(
          text,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
      );
    },
    'AccessibleCard': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final child = Padding(
        padding: const EdgeInsets.all(16),
        child: source.child(<Object>['child']),
      );

      return Semantics(
        label: label,
        hint: hint,
        button: onTap != null,
        container: true,
        child: Card(
          elevation: source.v<double>(<Object>['elevation']) ?? 2,
          clipBehavior: Clip.antiAlias,
          child: onTap != null
              ? InkWell(onTap: onTap, child: child)
              : child,
        ),
      );
    },
  });
}

/// Custom local form widgets for RFW that emit structured field events.
LocalWidgetLibrary createAcessiliaFormWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    'AccessibleTextField': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? '';
      final hint = source.v<String>(<Object>['hint']);
      final maxLines = source.v<int>(<Object>['maxLines']) ?? 1;
      final initialValue = source.v<String>(<Object>['initialValue']) ?? '';
      final obscureText = source.v<bool>(<Object>['obscureText']) ?? false;
      final onChanged = source.handler(
        <Object>['onChanged'],
        (HandlerTrigger trigger) =>
            (String value) => trigger(<String, Object>{'value': value}),
      );

      return Semantics(
        label: label,
        textField: true,
        child: TextFormField(
          initialValue: initialValue,
          obscureText: obscureText,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
          onChanged: onChanged,
        ),
      );
    },
    'AccessibleSwitchTile': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      final subtitle = source.v<String>(<Object>['subtitle']);
      final value = source.v<bool>(<Object>['value']) ?? false;
      final onChanged = source.handler(
        <Object>['onChanged'],
        (HandlerTrigger trigger) =>
            (bool next) => trigger(<String, Object>{'value': next}),
      );

      return SwitchListTile(
        title: Text(title),
        subtitle: subtitle != null ? Text(subtitle) : null,
        value: value,
        onChanged: onChanged,
      );
    },
  });
}
