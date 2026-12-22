/* Test-only inert object. It implements no renderer and holds no application state. */
#ifdef _WIN32
# define EXP __declspec(dllexport)
# define IMP __declspec(dllimport)
#else
# define EXP __attribute__((visibility("default")))
# define IMP
#endif
#ifdef QA_DEP
EXP int qa_private_dependency(void) {return 1;}
#elif defined(QA_LINK_DEP)
IMP int qa_private_dependency(void);
EXP int qa_fixture_probe(void) {return qa_private_dependency();}
#else
EXP int qa_fixture_probe(void) {return 1;}
#endif
