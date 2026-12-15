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
      final liveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;
      final child = source.child(<Object>['child']);

      // On desktop, make static content focusable for screen readers (NVDA/Tab navigation)
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      final semantics = Semantics(
        label: label,
        hint: hint,
        header: isHeader,
        button: isButton,
        container: true,
        liveRegion: liveRegion,
        child: child,
      );

      if (isDesktop && (label != null || hint != null || isHeader)) {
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
    'SemanticHeader': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final level = source.v<int>(<Object>['level']) ?? 1;

      // On desktop, make headers focusable for screen reader navigation
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      // Use appropriate text style based on header level
      TextStyle? style;
      switch (level) {
        case 1:
          style = Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold);
          break;
        case 2:
          style = Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold);
          break;
        case 3:
          style = Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold);
          break;
        default:
          style = Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600);
      }

      final headerWidget = Semantics(
        header: true,
        child: Text(
          text,
          style: style,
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
      final elevation = source.v<double>(<Object>['elevation']) ?? 2;
      final child = Padding(
        padding: const EdgeInsets.all(16),
        child: source.child(<Object>['child']),
      );

      final cardWidget = Card(
        elevation: elevation,
        clipBehavior: Clip.antiAlias,
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                child: child,
              )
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
    'AccessibleListTile': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      final subtitle = source.v<String>(<Object>['subtitle']);
      final trailing = source.optionalChild(<Object>['trailing']);
      final leading = source.optionalChild(<Object>['leading']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);

      // On desktop, make list tiles focusable for keyboard navigation
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      Widget tile = ListTile(
        title: Text(title),
        subtitle: subtitle != null ? Text(subtitle) : null,
        leading: leading,
        trailing: trailing,
        onTap: enabled ? onTap : null,
        enabled: enabled,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        minLeadingWidth: 24,
        minVerticalPadding: 12, // Larger touch target for mobile
      );

      final semantics = Semantics(
        label: label ?? (subtitle != null ? '$title, $subtitle' : title),
        hint: hint,
        button: onTap != null,
        enabled: enabled,
        container: true,
        child: tile,
      );

      if (isDesktop) {
        return FocusableActionDetector(
          autofocus: false,
          enabled: enabled,
          onFocusChange: (_) {},
          actions: <Type, Action<Intent>>{},
          child: semantics,
        );
      }

      // On mobile, ensure minimum touch target size
      return Semantics(
        label: label ?? (subtitle != null ? '$title, $subtitle' : title),
        hint: hint,
        button: onTap != null,
        enabled: enabled,
        container: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: tile,
        ),
      );
    },
    'AccessibleText': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final style = source.v<Map<String, dynamic>>(<Object>['style']);
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isLiveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;

      // On desktop, make text focusable for screen reader navigation
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      TextStyle? textStyle;
      if (style != null) {
        textStyle = TextStyle(
          fontSize: (style['fontSize'] as num?)?.toDouble(),
          fontWeight: style['fontWeight'] != null
              ? FontWeight.values.firstWhere(
                  (e) => e.toString() == 'FontWeight.${style['fontWeight']}',
                  orElse: () => FontWeight.normal,
                )
              : null,
          color: style['color'] != null
              ? Color(int.parse(style['color'].toString().replaceAll('#', '0xFF')))
              : null,
        );
      }

      final textWidget = Text(
        text,
        style: textStyle,
      );

      final semantics = Semantics(
        label: label ?? text,
        hint: hint,
        liveRegion: isLiveRegion,
        container: true,
        child: textWidget,
      );

      if (isDesktop && (label != null || hint != null || isLiveRegion)) {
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
      final errorText = source.v<String>(<Object>['errorText']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final prefixIcon = source.optionalChild(<Object>['prefixIcon']);
      final suffixIcon = source.optionalChild(<Object>['suffixIcon']);

      final textField = TextFormField(
        initialValue: initialValue,
        obscureText: obscureText,
        maxLines: maxLines,
        enabled: enabled,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          errorText: errorText,
          border: const OutlineInputBorder(),
          prefixIcon: prefixIcon,
          suffixIcon: suffixIcon,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        ),
        onChanged: onChanged,
      );

      // On desktop, TextFormField is already focusable
      // On mobile, wrap with Semantics for better TalkBack/VoiceOver support
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      if (isDesktop) {
        return textField;
      }

      return Semantics(
        label: label,
        hint: hint,
        textField: true,
        enabled: enabled,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56), // Minimum touch target
          child: textField,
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
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;

      final switchTile = SwitchListTile(
        title: Text(title),
        subtitle: subtitle != null ? Text(subtitle) : null,
        value: value,
        onChanged: enabled ? onChanged : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        dense: false,
      );

      // On desktop, SwitchListTile is already focusable
      // On mobile, add semantics for better TalkBack/VoiceOver support
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      if (isDesktop) {
        return switchTile;
      }

      return Semantics(
        label: label ?? title,
        hint: hint,
        toggled: value,
        enabled: enabled,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: switchTile,
        ),
      );
    },
    'AccessibleButton': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? '';
      final hint = source.v<String>(<Object>['hint']);
      final onPressed = source.voidHandler(<Object>['onPressed']);
      final child = source.optionalChild(<Object>['child']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final variant = source.v<String>(<Object>['variant']) ?? 'elevated'; // elevated, outlined, text
      final icon = source.optionalChild(<Object>['icon']);
      final isLoading = source.v<bool>(<Object>['isLoading']) ?? false;

      Widget button;
      final buttonChild = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[icon, const SizedBox(width: 8)],
          if (isLoading)
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (child != null)
            child
          else
            Text(label),
        ],
      );

      switch (variant) {
        case 'outlined':
          button = OutlinedButton(
            onPressed: enabled && !isLoading ? onPressed : null,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(88, 48), // Minimum touch target
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            child: buttonChild,
          );
          break;
        case 'text':
          button = TextButton(
            onPressed: enabled && !isLoading ? onPressed : null,
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            child: buttonChild,
          );
          break;
        default:
          button = ElevatedButton(
            onPressed: enabled && !isLoading ? onPressed : null,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(88, 48), // Minimum touch target
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            child: buttonChild,
          );
      }

      // On desktop, buttons are already focusable
      // On mobile, add semantics for better TalkBack/VoiceOver support
      final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
          Theme.of(context).platform == TargetPlatform.macOS ||
          Theme.of(context).platform == TargetPlatform.linux;

      if (isDesktop) {
        return button;
      }

      return Semantics(
        label: label,
        hint: hint,
        button: true,
        enabled: enabled && !isLoading,
        child: button,
      );
    },
  });
}
