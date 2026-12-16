// What both entry points print: one `key=value` line per answer, so the test
// can require the segments to answer as the whole-program data does.
import 'package:seg_app/seg_app.dart';
import 'package:seg_base/seg_base.dart';
import 'package:tom_reflection/tom_reflection.dart';

void report() {
  final child = segReflector.reflect(Child());
  final childType = segReflector.reflectType(Child) as ClassMirror;
  print('child.hello=${child.invoke('hello', [])}');
  print('child.shared=${child.invoke('shared', [])}');
  print('child.count=${child.invokeGetter('count')}');
  print('child.who=${child.invoke('who', [])}');
  print('child.superclass=${childType.superclass!.simpleName}');
  print(
    'child.members='
    '${(childType.instanceMembers.keys.toList()..sort()).join(',')}',
  );
  final who = childType.declarations['who'] as MethodMirror;
  print('child.who.default=${who.parameters.single.defaultValue}');
  print('child.who.metadata=${(who.metadata.single as Marker).label}');
  final tagged = childType.declarations['tagged'] as MethodMirror;
  print('child.tagged.metadata=${(tagged.metadata.single as Tagged).label}');
  print(
    'child.who.owner=${childType.instanceMembers['who']!.owner.simpleName}',
  );
  print(
    'child.shared.owner='
    '${childType.instanceMembers['shared']!.owner.simpleName}',
  );
  final parent = childType.declarations['parent'] as VariableMirror;
  print('child.parent.reflectedType=${parent.reflectedType}');
  print('child.parent.type=${parent.type.simpleName}');
  final tags = childType.declarations['tags'] as VariableMirror;
  print('child.tags.reflectedType=${tags.reflectedType}');
  final self = childType.declarations['self'] as MethodMirror;
  print('child.self.reflectedReturnType=${self.reflectedReturnType}');
  final mixedType = segReflector.reflectType(Mixed) as ClassMirror;
  final mixed = segReflector.reflect(Mixed());
  print('mixed.greet=${mixed.invoke('greet', [])}');
  print('mixed.own=${mixed.invoke('own', [])}');
  print('mixed.hello=${mixed.invoke('hello', [])}');
  print('mixed.mixin=${mixedType.superclass!.mixin.simpleName}');
  print(
    'mixed.members='
    '${(mixedType.instanceMembers.keys.toList()..sort()).join(',')}',
  );
  print('other.id=${secondReflector.reflect(Other()).invoke('id', [])}');
  final scaled = childType.declarations['scaled'] as MethodMirror;
  print(
    'child.scaled.defaults='
    '${scaled.parameters.map((parameter) => parameter.defaultValue).join(',')}',
  );
  final toleranceType = segReflector.reflectType(Tolerance) as ClassMirror;
  final constructor = toleranceType.declarations.values
      .whereType<MethodMirror>()
      .singleWhere((member) => member.isConstructor);
  print(
    'tolerance.defaults='
    '${constructor.parameters.map((parameter) => parameter.defaultValue).join(',')}',
  );
  final tolerance = segReflector.reflect(toleranceType.newInstance('', []));
  print(
    'tolerance.values='
    '${['distance', 'time', 'velocity'].map(tolerance.invokeGetter).join(',')}',
  );
}
