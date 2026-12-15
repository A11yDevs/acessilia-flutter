import 'package:flutter/material.dart';
import 'package:rfw/rfw.dart';

/// Custom local widgets providing first-class [Semantics] and accessibility
/// support for Remote Flutter Widgets (RFW).
LocalWidgetLibrary createAcessiliaAccessibilityWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    'AccessibleSemantics': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isHeader = source.v<bool>(<Object>['isHeader']) ?? false;
      final isButton = source.v<bool>(<Object>['isButton']) ?? false;
      final child = source.child(<Object>['child']);

      // On desktop, make static content focusable for screen readers (NVDA/Tab navigation)
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      if (isDesktop && (label != null || hint != null || isHeader)) {
        return FocusableActionDetector(
          autofocus: false,
          enabled: true,
          onFocusChange: (_) {},
          actions: <Type, Action<Intent>>{},
          child: Semantics(
            label: label,
            hint: hint,
            header: isHeader,
            button: isButton,
            container: true,
            child: child,
          ),
        );
      }

      return Semantics(
        label: label,
        hint: hint,
        header: isHeader,
        button: isButton,
        container: true,
        child: child,
      );
    },
    'SemanticHeader': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';

      // On desktop, make headers focusable for screen reader navigation
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      final headerWidget = Semantics(
        header: true,
        child: Text(
          text,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
      );

      if (isDesktop) {
        return FocusableActionDetector(
          autofocus: false,
          enabled: true,
          onFocusChange: (_) {},
          actions: <Type, Action<Intent>>{},
          child: headerWidget,
        );
      }

      return headerWidget;
    },
    'AccessibleCard': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final child = Padding(
        padding: const EdgeInsets.all(16),
        child: source.child(<Object>['child']),
      );

      final cardWidget = Card(
        elevation: source.v<double>(<Object>['elevation']) ?? 2,
        clipBehavior: Clip.antiAlias,
        child: onTap != null
            ? InkWell(onTap: onTap, child: child)
            : child,
      );

      final semantics = Semantics(
        label: label,
        hint: hint,
        button: onTap != null,
        container: true,
        child: cardWidget,
      );

      // On desktop, make cards focusable for screen reader navigation
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      if (isDesktop) {
        return FocusableActionDetector(
          autofocus: false,
          enabled: true,
          onFocusChange: (_) {},
          actions: <Type, Action<Intent>>{},
          child: semantics,
        );
      }

      return semantics;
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
