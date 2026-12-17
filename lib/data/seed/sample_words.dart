import '../models/word.dart';

const sampleWords = <Word>[
  Word(
    id: 1,
    spelling: 'abandon',
    phonetic: '/əˈbændən/',
    definitions: [
      WordDefinition(partOfSpeech: 'v.', meaning: '放弃；抛弃；遗弃'),
      WordDefinition(partOfSpeech: 'n.', meaning: '放任；纵情'),
    ],
    examples: [
      WordExample(
        en: 'She refused to abandon her dream of becoming a writer.',
        zh: '她拒绝放弃成为作家的梦想。',
      ),
      WordExample(
        en: 'The crew had to abandon the sinking ship.',
        zh: '船员们不得不弃船逃生。',
      ),
    ],
    mnemonic: 'a + band + on：乐队解散了，只能放弃巡演。',
    forms: [
      '过去式：abandoned',
      '过去分词：abandoned',
      '现在分词：abandoning',
      '名词：abandonment',
    ],
    tags: ['CET4', '高频'],
  ),
  Word(
    id: 2,
    spelling: 'benevolent',
    phonetic: '/bəˈnevələnt/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '仁慈的；乐善好施的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '慈善性质的'),
    ],
    examples: [
      WordExample(
        en: 'The benevolent old man donated all his savings to the school.',
        zh: '那位仁慈的老人把毕生积蓄捐给了学校。',
      ),
    ],
    mnemonic: 'bene（好）+ vol（意愿）+ ent：怀着善意的人。',
    forms: ['比较级：more benevolent', '最高级：most benevolent', '名词：benevolence'],
    tags: ['CET6', 'GRE'],
  ),
  Word(
    id: 3,
    spelling: 'candid',
    phonetic: '/ˈkændɪd/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '坦率的；直言不讳的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '公正的；不偏不倚的'),
    ],
    examples: [
      WordExample(
        en: 'To be candid, I do not think the plan will work.',
        zh: '坦率地说，我认为这个计划行不通。',
      ),
    ],
    mnemonic: 'cand（白，发光）+ id：心里亮堂，说话坦率。',
    forms: ['副词：candidly', '名词：candor', '名词：candour'],
    tags: ['CET6', '考研'],
  ),
  Word(
    id: 4,
    spelling: 'diligent',
    phonetic: '/ˈdɪlɪdʒənt/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '勤奋的；用功的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '费尽心血的；细致的'),
    ],
    examples: [
      WordExample(
        en: 'A diligent student reviews new words every day.',
        zh: '勤奋的学生每天复习新词。',
      ),
    ],
    mnemonic: 'dilig（看重）+ ent：看重学问，所以勤奋。',
    forms: ['副词：diligently', '名词：diligence', '比较级：more diligent'],
    tags: ['CET4', '考研'],
  ),
  Word(
    id: 5,
    spelling: 'elaborate',
    phonetic: '/ɪˈlæbərət/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '精心制作的；复杂精细的'),
      WordDefinition(partOfSpeech: 'v.', meaning: '详细阐述；精心制作'),
    ],
    examples: [
      WordExample(
        en: 'She gave an elaborate explanation of the algorithm.',
        zh: '她对算法做了详尽的解释。',
      ),
    ],
    mnemonic: 'e（出）+ labor（劳动）+ ate：花大量劳动做出来的。',
    forms: ['副词：elaborately', '名词：elaboration', '过去式：elaborated'],
    tags: ['CET6', '考研'],
  ),
  Word(
    id: 6,
    spelling: 'fragile',
    phonetic: '/ˈfrædʒaɪl/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '易碎的；脆弱的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '虚弱的；不牢固的'),
    ],
    examples: [
      WordExample(
        en: 'The old letter is too fragile to handle.',
        zh: '这封旧信太脆弱，经不起翻动。',
      ),
    ],
    mnemonic: 'frag（破碎）+ ile（易…的）：容易破碎的。',
    forms: ['名词：fragility', '副词：fragilely', '比较级：more fragile'],
    tags: ['CET4', 'IELTS'],
  ),
  Word(
    id: 7,
    spelling: 'genuine',
    phonetic: '/ˈdʒenjuɪn/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '真正的；非伪造的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '真诚的；诚实的'),
    ],
    examples: [
      WordExample(en: 'Her smile was warm and genuine.', zh: '她的微笑温暖而真诚。'),
    ],
    mnemonic: 'genu（出生）+ ine：与生俱来的，才是真正的。',
    forms: ['副词：genuinely', '名词：genuineness', '比较级：more genuine'],
    tags: ['CET4', '高频'],
  ),
  Word(
    id: 8,
    spelling: 'humble',
    phonetic: '/ˈhʌmbl/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '谦逊的；虚心的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '卑微的；简陋的'),
      WordDefinition(partOfSpeech: 'v.', meaning: '使谦卑；使感到卑微'),
    ],
    examples: [
      WordExample(
        en: 'Despite his success, he remained humble.',
        zh: '尽管取得了成功，他依然谦逊。',
      ),
    ],
    mnemonic: 'hum（土）+ ble：贴近土地，姿态谦卑。',
    forms: ['比较级：humbler', '最高级：humblest', '名词：humility', '副词：humbly'],
    tags: ['CET4'],
  ),
  Word(
    id: 9,
    spelling: 'immense',
    phonetic: '/ɪˈmens/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '巨大的；广大的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '极好的；非凡的（口语）'),
    ],
    examples: [
      WordExample(
        en: 'The project took an immense amount of effort.',
        zh: '这个项目耗费了巨大的努力。',
      ),
    ],
    mnemonic: 'im（不）+ mens（测量）+ e：大到无法测量。',
    forms: ['副词：immensely', '名词：immensity', '比较级：more immense'],
    tags: ['CET6', 'IELTS'],
  ),
  Word(
    id: 10,
    spelling: 'jovial',
    phonetic: '/ˈdʒoʊviəl/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '快乐的；开朗的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '热情友好的'),
    ],
    examples: [
      WordExample(
        en: 'His jovial laughter filled the room.',
        zh: '他爽朗的笑声充满了房间。',
      ),
    ],
    mnemonic: 'Jove（朱庇特）+ ial：像快乐之神一样开朗。',
    forms: ['副词：jovially', '名词：joviality', '比较级：more jovial'],
    tags: ['GRE', '文学'],
  ),
  Word(
    id: 11,
    spelling: 'keen',
    phonetic: '/kiːn/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '热切的；渴望的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '敏锐的；锋利的'),
    ],
    examples: [
      WordExample(en: 'She has a keen eye for detail.', zh: '她对细节有敏锐的眼光。'),
    ],
    mnemonic: 'kee（看）+ n：目光锐利，洞察入微。',
    forms: ['比较级：keener', '最高级：keenest', '副词：keenly', '名词：keenness'],
    tags: ['CET4', '高频'],
  ),
  Word(
    id: 12,
    spelling: 'lucid',
    phonetic: '/ˈluːsɪd/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '清晰的；易懂的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '神志清醒的'),
    ],
    examples: [
      WordExample(
        en: 'The professor gave a lucid explanation of quantum mechanics.',
        zh: '教授对量子力学做了清晰的解释。',
      ),
    ],
    mnemonic: 'luc（光）+ id：像光照进来一样清晰。',
    forms: ['副词：lucidly', '名词：lucidity', '比较级：more lucid'],
    tags: ['GRE', '考研'],
  ),
  Word(
    id: 13,
    spelling: 'meticulous',
    phonetic: '/məˈtɪkjələs/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '一丝不苟的；极仔细的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '谨小慎微的'),
    ],
    examples: [
      WordExample(
        en: 'He is meticulous about every detail of the design.',
        zh: '他对设计的每个细节都一丝不苟。',
      ),
    ],
    mnemonic: 'metic（害怕）+ ulous：怕出错，所以格外细致。',
    forms: ['副词：meticulously', '名词：meticulousness', '比较级：more meticulous'],
    tags: ['GRE', '写作'],
  ),
  Word(
    id: 14,
    spelling: 'nostalgic',
    phonetic: '/nɒˈstældʒɪk/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '怀旧的；令人怀念的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '思乡的'),
    ],
    examples: [
      WordExample(
        en: 'The old song made her feel nostalgic.',
        zh: '那首老歌让她感到怀旧。',
      ),
    ],
    mnemonic: 'nost（回家）+ alg（痛）+ ic：想家想到心痛。',
    forms: ['副词：nostalgically', '名词：nostalgia', '比较级：more nostalgic'],
    tags: ['IELTS', '情感'],
  ),
  Word(
    id: 15,
    spelling: 'optimistic',
    phonetic: '/ˌɒptɪˈmɪstɪk/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '乐观的；抱乐观看法的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '积极的；充满希望的'),
    ],
    examples: [
      WordExample(
        en: 'She stays optimistic even in difficult times.',
        zh: '即使在困难时期她也保持乐观。',
      ),
    ],
    mnemonic: 'optim（最好）+ ist + ic：总相信最好的结果。',
    forms: ['副词：optimistically', '名词：optimism', '反义词：pessimistic'],
    tags: ['CET4', '高频'],
  ),
  Word(
    id: 16,
    spelling: 'persistent',
    phonetic: '/pəˈsɪstənt/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '坚持不懈的；执着的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '持续存在的；反复出现的'),
    ],
    examples: [
      WordExample(
        en: 'His persistent efforts finally paid off.',
        zh: '他坚持不懈的努力终于有了回报。',
      ),
    ],
    mnemonic: 'per（贯穿）+ sist（站）+ ent：一直站到最后。',
    forms: ['副词：persistently', '名词：persistence', '动词：persist'],
    tags: ['CET6', '考研'],
  ),
  Word(
    id: 17,
    spelling: 'quintessential',
    phonetic: '/ˌkwɪntɪˈsenʃl/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '典型的；最具代表性的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '精髓的；本质的'),
    ],
    examples: [
      WordExample(
        en: 'This cafe is the quintessential example of retro style.',
        zh: '这家咖啡馆是复古风格的典型代表。',
      ),
    ],
    mnemonic: 'quint（第五元素）+ essential（本质）：构成事物精髓的第五元素。',
    forms: ['副词：quintessentially', '名词：quintessence'],
    tags: ['GRE', '写作'],
  ),
  Word(
    id: 18,
    spelling: 'resilient',
    phonetic: '/rɪˈzɪliənt/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '有弹性的；能复原的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '适应力强的；坚韧的'),
    ],
    examples: [
      WordExample(
        en: 'Children are often more resilient than adults expect.',
        zh: '孩子的恢复力往往超出大人的想象。',
      ),
    ],
    mnemonic: 're（回）+ sil（跳）+ ient：受挫后能弹回来。',
    forms: ['副词：resiliently', '名词：resilience', '比较级：more resilient'],
    tags: ['IELTS', '高频'],
  ),
  Word(
    id: 19,
    spelling: 'subtle',
    phonetic: '/ˈsʌtl/',
    definitions: [
      WordDefinition(partOfSpeech: 'adj.', meaning: '微妙的；不易察觉的'),
      WordDefinition(partOfSpeech: 'adj.', meaning: '巧妙的；敏锐的'),
    ],
    examples: [
      WordExample(
        en: 'There is a subtle difference between the two colors.',
        zh: '这两种颜色之间有细微的差别。',
      ),
    ],
    mnemonic: 'sub（下）+ tle：藏在表面之下，不易察觉。',
    forms: ['比较级：subtler', '最高级：subtlest', '副词：subtly', '名词：subtlety'],
    tags: ['CET6', '高频'],
  ),
  Word(
    id: 20,
    spelling: 'thrive',
    phonetic: '/θraɪv/',
    definitions: [
      WordDefinition(partOfSpeech: 'v.', meaning: '茁壮成长；繁荣'),
      WordDefinition(partOfSpeech: 'v.', meaning: '成功；蓬勃发展'),
    ],
    examples: [
      WordExample(
        en: 'Plants thrive in warm, humid weather.',
        zh: '植物在温暖潮湿的天气里茁壮成长。',
      ),
    ],
    mnemonic: 'thrive 与 drive 同韵：有动力就能蓬勃生长。',
    forms: ['过去式：thrived', '过去分词：thrived', '现在分词：thriving', '第三人称单数：thrives'],
    tags: ['CET4', '高频'],
  ),
];
