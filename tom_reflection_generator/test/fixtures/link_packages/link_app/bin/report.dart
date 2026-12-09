// What both entry points print, one `key=value` line per answer.
import 'package:link_app/link_app.dart';
import 'package:link_bottom/link_bottom.dart';
import 'package:link_left/link_left.dart';
import 'package:link_right/link_right.dart';
import 'package:tom_reflection/tom_reflection.dart';

void report() {
  for (final (type, instance) in [
    (Animal, Animal()),
    (Dog, Dog()),
    (Cat, Cat()),
    (Puppy, Puppy()),
  ]) {
    final mirror = linkReflector.reflectType(type) as ClassMirror;
    final members = mirror.instanceMembers.keys.toList()..sort();
    print('$type.members=${members.join(',')}');
    print('$type.superclass=${mirror.superclass?.simpleName}');
    print('$type.sound=${linkReflector.reflect(instance).invoke('sound', [])}');
    print('$type.name=${linkReflector.reflect(instance).invoke('name', [])}');
    print(
      '$type.sound.owner=${mirror.instanceMembers['sound']!.owner.simpleName}',
    );
  }
  print('Puppy.fetch=${linkReflector.reflect(Puppy()).invoke('fetch', [])}');
  print('Puppy.play=${linkReflector.reflect(Puppy()).invoke('play', [])}');
  final puppy = linkReflector.reflectType(Puppy) as ClassMirror;
  final pal = puppy.declarations['pal'] as VariableMirror;
  print(
    'Puppy.pal.reflectedType='
    '${pal.hasReflectedType ? pal.reflectedType : '-'}',
  );
  print('Puppy.pal.type=${pal.type.simpleName}');
  final toys = puppy.declarations['toys'] as VariableMirror;
  print(
    'Puppy.toys.reflectedType='
    '${toys.hasReflectedType ? toys.reflectedType : '-'}',
  );
  final mother = puppy.declarations['mother'] as MethodMirror;
  print(
    'Puppy.mother.reflectedReturnType='
    '${mother.hasReflectedReturnType ? mother.reflectedReturnType : '-'}',
  );
  final annotated =
      linkReflector.annotatedClasses.map((c) => c.simpleName).toList()..sort();
  print('annotatedClasses=${annotated.join(',')}');
  // Discovery walks annotatedClasses in order, and the first of two classes
  // claiming one thing wins (a route, a bean): the program's own come first.
  print(
    'annotatedClasses.first='
    '${linkReflector.annotatedClasses.first.simpleName}',
  );
}
