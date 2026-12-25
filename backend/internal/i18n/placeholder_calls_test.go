package i18n

import (
	"fmt"
	"go/ast"
	"go/constant"
	"go/token"
	"go/types"
	"maps"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/tools/go/packages"
)

// The placeholder check: every place the code renders a message passes the
// placeholders the English text uses, and no other than those and
// extraPlaceholders.
//
// It type-checks the module and follows each function path by path (if,
// switch and loops), keeping for each local variable the message ids it may
// hold and the data keys it certainly holds. A function that passes a message
// id it was given on to a renderer is a renderer too, and its callers are
// checked. Whatever it cannot work out is reported as a problem, never
// skipped: write the call so that the id and the data are plain to see.

// sinkSpec is how a function renders: which argument is the message id, which
// is the data (-1: the fixed keys), and whether it offers {{.Count}}.
type sinkSpec struct {
	id, data int
	keys     []string
	count    bool
	countArg int // index of an argument that offers a count unless it is nil; 0 for none
}

// primitives are the renderers of this package, by types.Func.FullName
// without the module path. Functions that only pass an id on to one of them
// are found by the check itself.
var primitives = map[string]sinkSpec{
	"Render":                   {id: 1, data: 2},
	"RenderPlural":             {id: 1, data: 3, count: true},
	"RenderContext":            {id: 1, data: 2},
	"RenderPluralContext":      {id: 1, data: 3, count: true},
	"renderOrID":               {id: 1, data: 3, countArg: 2},
	"renderReporting":          {id: 1, data: 3, countArg: 2},
	"render":                   {id: 1, data: 3, countArg: 2},
	"(*Composer).Render":       {id: 0, data: 1},
	"(*Composer).RenderPlural": {id: 0, data: 2, count: true},
	"(*Composer).Piece":        {id: 0, data: 1},
}

type kind int

const (
	vUnknown kind = iota
	vIDs          // one of these message ids
	vData         // data holding at least these keys
	vParam        // a parameter of the function being followed
	vCarried      // a field of a struct that holds a message and its data
	vTable        // a struct of message ids, or a map or array of them
)

type value struct {
	kind   kind
	set    map[string]bool // ids, or data keys
	obj    types.Object    // the parameter, or the struct carried from
	fields map[string]map[string]bool
}

func (v value) String() string {
	out := fmt.Sprint(v.kind, slices.Sorted(maps.Keys(v.set)))
	if v.obj != nil {
		out += fmt.Sprint("@", v.obj.Pos())
	}
	for _, f := range slices.Sorted(maps.Keys(v.fields)) {
		out += f + fmt.Sprint(slices.Sorted(maps.Keys(v.fields[f])))
	}
	return out
}

type env map[types.Object]value

// param says which function a parameter belongs to, and its position.
type param struct {
	owner types.Object
	index int
}

type messageChecker struct {
	fset    *token.FileSet
	module  string
	i18n    string
	forms   map[string]map[string]bool // message id to the placeholders English uses
	extra   map[MessageID][]string
	decls   map[*types.Func]*funcDecl
	vars    map[*types.Var]*varDecl
	named   []types.Type
	params  map[types.Object]param
	derived map[types.Object][]sinkSpec
	changed bool

	visited  map[ast.Node]bool
	problems map[string]bool
	busy     map[types.Object]bool
	returns  map[*types.Func][]value
}

type funcDecl struct {
	decl *ast.FuncDecl
	info *types.Info
}

type varDecl struct {
	expr ast.Expr
	info *types.Info
}

// frame is the function being followed.
type frame struct {
	info    *types.Info
	results *[][]value // the values of each return statement, when wanted
}

const maxPaths = 4000

// checkPlaceholderCalls loads the packages matching pattern below dir, which
// has go.mod above it, and returns what is wrong with their calls.
func checkPlaceholderCalls(t *testing.T, dir, pattern string) []string {
	t.Helper()
	root, err := filepath.Abs(filepath.Join("..", ".."))
	require.NoError(t, err)
	cfg := &packages.Config{
		Context: t.Context(),
		Mode: packages.NeedName | packages.NeedFiles | packages.NeedSyntax | packages.NeedTypes |
			packages.NeedTypesInfo | packages.NeedImports | packages.NeedDeps,
		Dir: dir,
	}
	pkgs, err := packages.Load(cfg, pattern)
	require.NoError(t, err)
	require.NotEmpty(t, pkgs)

	module := modulePath(t, filepath.Join(root, "go.mod"))
	c := &messageChecker{
		module: module, i18n: module + "/internal/i18n", extra: extraPlaceholders,
		forms: map[string]map[string]bool{}, decls: map[*types.Func]*funcDecl{}, vars: map[*types.Var]*varDecl{},
		params: map[types.Object]param{}, derived: map[types.Object][]sinkSpec{},
	}
	for id, m := range parsed(t)[English] {
		c.forms[id] = map[string]bool{}
		for _, text := range forms(m) {
			for _, f := range fields(t, text) {
				c.forms[id][f] = true
			}
		}
	}

	// Declarations of every package of the module that was loaded, imports
	// included: a call's id may come from a function of another package.
	var roots []*packages.Package
	packages.Visit(pkgs, nil, func(p *packages.Package) {
		if p.PkgPath != module && !strings.HasPrefix(p.PkgPath, module+"/") {
			return
		}
		for _, e := range p.Errors {
			require.Fail(t, "package does not load", "%s: %s", p.PkgPath, e)
		}
		c.fset = p.Fset
		c.declare(p)
		if slices.Contains(pkgs, p) {
			roots = append(roots, p)
		}
	})

	// Follow everything until no new renderer is found, then report.
	for {
		c.changed = false
		c.visited, c.problems = map[ast.Node]bool{}, map[string]bool{}
		c.busy, c.returns = map[types.Object]bool{}, map[*types.Func][]value{}
		for _, p := range roots {
			c.follow(p)
		}
		if !c.changed {
			break
		}
	}
	for _, p := range roots {
		c.unreached(p)
	}
	return slices.Sorted(maps.Keys(c.problems))
}

func (c *messageChecker) declare(p *packages.Package) {
	for _, f := range p.Syntax {
		for _, d := range f.Decls {
			switch d := d.(type) {
			case *ast.FuncDecl:
				if fn, ok := p.TypesInfo.Defs[d.Name].(*types.Func); ok {
					c.decls[fn] = &funcDecl{d, p.TypesInfo}
					c.declareParams(fn, fn.Type().(*types.Signature))
				}
			case *ast.GenDecl:
				for _, spec := range d.Specs {
					vs, ok := spec.(*ast.ValueSpec)
					if !ok || d.Tok != token.VAR || len(vs.Names) != len(vs.Values) {
						continue
					}
					for i, name := range vs.Names {
						if v, ok := p.TypesInfo.Defs[name].(*types.Var); ok {
							c.vars[v] = &varDecl{vs.Values[i], p.TypesInfo}
						}
					}
				}
			}
		}
	}
	scope := p.Types.Scope()
	for _, name := range scope.Names() {
		if tn, ok := scope.Lookup(name).(*types.TypeName); ok && !types.IsInterface(tn.Type()) {
			c.named = append(c.named, tn.Type())
		}
	}
}

func (c *messageChecker) declareParams(owner types.Object, sig *types.Signature) {
	for i := range sig.Params().Len() {
		if v := sig.Params().At(i); c.isNamed(v.Type(), "MessageID") || c.isNamed(v.Type(), "Data") {
			c.params[v] = param{owner, i}
		}
	}
}

func (c *messageChecker) follow(p *packages.Package) {
	for _, f := range p.Syntax {
		for _, d := range f.Decls {
			switch d := d.(type) {
			case *ast.FuncDecl:
				if d.Body != nil {
					c.block(&frame{info: p.TypesInfo}, d.Body.List, []env{{}})
				}
			case *ast.GenDecl:
				if d.Tok != token.VAR {
					continue
				}
				for _, spec := range d.Specs {
					for _, v := range spec.(*ast.ValueSpec).Values {
						c.eval(&frame{info: p.TypesInfo}, v, env{})
					}
				}
			}
		}
	}
}

func (c *messageChecker) fail(n ast.Node, format string, args ...any) {
	pos := c.fset.Position(n.Pos())
	c.problems[fmt.Sprintf("%s/%s:%d: ", filepath.Base(filepath.Dir(pos.Filename)), filepath.Base(pos.Filename), pos.Line)+
		fmt.Sprintf(format, args...)] = true
}

// unreached reports what renders or holds a message and was never followed,
// and renderers used other than by calling them.
func (c *messageChecker) unreached(p *packages.Package) {
	info := p.TypesInfo
	called := map[*ast.Ident]bool{}
	for _, f := range p.Syntax {
		c.jumps(info, f)
		ast.Inspect(f, func(n ast.Node) bool {
			switch n := n.(type) {
			case *ast.AssignStmt:
				for _, l := range n.Lhs {
					c.tableWrite(info, l)
				}
			case *ast.CallExpr:
				if id := calleeIdent(n); id != nil {
					called[id] = true
					if len(c.specs(info.Uses[id])) > 0 && !c.visited[n] {
						c.fail(n, "cannot follow this call of %s", id.Name)
					}
				}
			case *ast.CompositeLit:
				if idField, _ := carrierFields(info.TypeOf(n)); idField != nil && !c.visited[n] {
					c.fail(n, "cannot follow this value holding a message")
				}
			case *ast.Ident:
				if obj := info.Uses[n]; obj != nil && !called[n] && len(c.specs(obj)) > 0 {
					c.fail(n, "%s renders messages and is used without being called, so its calls cannot be checked", n.Name)
				}
			}
			return true
		})
	}
}

func calleeIdent(call *ast.CallExpr) *ast.Ident {
	fun := ast.Unparen(call.Fun)
	// An explicit instantiation of a generic function: f[T](...).
	switch f := fun.(type) {
	case *ast.IndexExpr:
		fun = f.X
	case *ast.IndexListExpr:
		fun = f.X
	}
	switch f := fun.(type) {
	case *ast.Ident:
		return f
	case *ast.SelectorExpr:
		return f.Sel
	}
	return nil
}

// specs returns how a call of obj renders, if it does. A method of a generic
// type is the one declared, and a call through an interface may reach any of
// its implementations, so it is checked as each of those that renders.
func (c *messageChecker) specs(obj types.Object) []sinkSpec {
	if fn, ok := obj.(*types.Func); ok {
		if recv := fn.Signature().Recv(); recv != nil && types.IsInterface(recv.Type()) {
			var out []sinkSpec
			for _, m := range c.implementations(fn) {
				out = append(out, c.specs(m)...)
			}
			return out
		}
		obj = fn.Origin()
	}
	if fn, ok := obj.(*types.Func); ok && fn.Pkg() != nil && fn.Pkg().Path() == c.i18n {
		name := strings.ReplaceAll(fn.FullName(), c.i18n+".", "")
		if s, ok := primitives[name]; ok {
			return []sinkSpec{s}
		}
	}
	return c.derived[obj]
}

// implementations lists the methods of the module's types that a call of the
// interface method may reach. A generic type cannot be matched against the
// interface, so each of its methods of that name counts.
func (c *messageChecker) implementations(fn *types.Func) []*types.Func {
	iface, ok := fn.Signature().Recv().Type().Underlying().(*types.Interface)
	if !ok {
		return nil
	}
	var out []*types.Func
	for _, t := range c.named {
		ptr := types.NewPointer(t)
		named, _ := t.(*types.Named)
		generic := named != nil && named.TypeParams().Len() > 0
		if !generic && !types.Implements(ptr, iface) {
			continue
		}
		obj, _, _ := types.LookupFieldOrMethod(ptr, true, fn.Pkg(), fn.Name())
		// A method promoted from an embedded interface is that interface's,
		// not an implementation.
		if m, ok := obj.(*types.Func); ok && !types.IsInterface(m.Signature().Recv().Type()) {
			out = append(out, m.Origin())
		}
	}
	return out
}

// holdsMessages reports whether a value of t is a message id or a table of
// them. A struct holding one message with its data is not a table.
func (c *messageChecker) holdsMessages(t types.Type, seen map[types.Type]bool) bool {
	if t == nil || seen[t] {
		return false
	}
	seen[t] = true
	if c.isNamed(t, "MessageID") {
		return true
	}
	switch u := t.Underlying().(type) {
	case *types.Pointer:
		return c.holdsMessages(u.Elem(), seen)
	case *types.Slice:
		return c.holdsMessages(u.Elem(), seen)
	case *types.Array:
		return c.holdsMessages(u.Elem(), seen)
	case *types.Map:
		return c.holdsMessages(u.Key(), seen) || c.holdsMessages(u.Elem(), seen)
	case *types.Struct:
		if id, _ := carrierFields(t); id != nil {
			return false
		}
		for f := range u.Fields() {
			if c.holdsMessages(f.Type(), seen) {
				return true
			}
		}
	}
	return false
}

func (c *messageChecker) isTable(t types.Type) bool {
	return !c.isNamed(t, "MessageID") && c.holdsMessages(t, map[types.Type]bool{})
}

// tableWrite reports a change of a table of messages: what it holds is read
// from its declaration, so a later write would go unseen.
func (c *messageChecker) tableWrite(info *types.Info, l ast.Expr) {
	switch e := ast.Unparen(l).(type) {
	case *ast.IndexExpr:
		if c.isTable(info.TypeOf(e.X)) {
			c.fail(e, "cannot follow a write to a table of messages")
		}
	case *ast.SelectorExpr:
		if sel, ok := info.Selections[e]; ok {
			if id, _ := carrierFields(sel.Recv()); id == nil && c.holdsMessages(sel.Type(), map[types.Type]bool{}) {
				c.fail(e, "cannot follow a write to a table of messages")
			}
			return
		}
		c.tableWrite(info, e.Sel)
	case *ast.StarExpr:
		if c.isTable(info.TypeOf(e)) {
			c.fail(e, "cannot follow a write to a table of messages")
		}
	case *ast.Ident:
		v, ok := info.Uses[e].(*types.Var)
		if ok && v.Pkg() != nil && v.Parent() == v.Pkg().Scope() && c.holdsMessages(v.Type(), map[types.Type]bool{}) {
			c.fail(e, "cannot follow a write to a table of messages")
		}
	}
}

// changesTracked reports whether n writes a message id or message data, so
// that jumping over a part of it, which is not followed, could matter.
func (c *messageChecker) changesTracked(info *types.Info, n ast.Node) bool {
	found := false
	ast.Inspect(n, func(n ast.Node) bool {
		assign, ok := n.(*ast.AssignStmt)
		if !ok {
			return true
		}
		for _, l := range assign.Lhs {
			if index, ok := ast.Unparen(l).(*ast.IndexExpr); ok {
				l = index.X
			}
			t := info.TypeOf(l)
			if t != nil && (c.isNamed(t, "Data") || c.holdsMessages(t, map[types.Type]bool{})) {
				found = true
			}
		}
		return true
	})
	return found
}

// jumps reports the branch statements that would make the check follow paths
// the program does not take: every fallthrough and goto, and a break or
// continue out of something that changes a message or its data.
func (c *messageChecker) jumps(info *types.Info, f *ast.File) {
	var stack []ast.Node
	ast.Inspect(f, func(n ast.Node) bool {
		if n == nil {
			stack = stack[:len(stack)-1]
			return true
		}
		stack = append(stack, n)
		b, ok := n.(*ast.BranchStmt)
		if !ok {
			return true
		}
		if b.Tok == token.FALLTHROUGH || b.Tok == token.GOTO {
			c.fail(b, "cannot follow %s", b.Tok)
			return true
		}
		for _, outer := range slices.Backward(stack) {
			target := false
			switch o := outer.(type) {
			case *ast.LabeledStmt:
				target = b.Label != nil && o.Label.Name == b.Label.Name
			case *ast.ForStmt, *ast.RangeStmt:
				target = b.Label == nil
			case *ast.SwitchStmt, *ast.TypeSwitchStmt, *ast.SelectStmt:
				target = b.Label == nil && b.Tok == token.BREAK
			}
			if target {
				if c.changesTracked(info, outer) {
					c.fail(b, "cannot follow %s past a change of a message or its data", b.Tok)
				}
				break
			}
		}
		return true
	})
}

func (c *messageChecker) isNamed(t types.Type, name string) bool {
	n, ok := types.Unalias(t).(*types.Named)
	return ok && n.Obj().Name() == name && n.Obj().Pkg() != nil && n.Obj().Pkg().Path() == c.i18n
}

// carrierFields returns the MessageID field and the Data field of a struct
// (or pointer to one) that holds exactly one message.
func carrierFields(t types.Type) (id, data *types.Var) {
	if t == nil {
		return nil, nil
	}
	if p, ok := t.Underlying().(*types.Pointer); ok {
		t = p.Elem()
	}
	s, ok := t.Underlying().(*types.Struct)
	if !ok {
		return nil, nil
	}
	ids := 0
	for f := range s.Fields() {
		switch named, _ := types.Unalias(f.Type()).(*types.Named); {
		case named != nil && named.Obj().Name() == "MessageID":
			id = f
			ids++
		case named != nil && named.Obj().Name() == "Data":
			data = f
		}
	}
	if ids != 1 {
		return nil, nil
	}
	return id, data
}

// sameField compares fields as declared, whatever a generic type was
// instantiated with.
func sameField(obj types.Object, field *types.Var) bool {
	v, ok := obj.(*types.Var)
	return ok && field != nil && v.Origin() == field.Origin()
}

// use checks one rendering of id with data.
func (c *messageChecker) use(n ast.Node, id, data value, count bool) {
	switch id.kind {
	case vParam:
		p := c.params[id.obj]
		spec := sinkSpec{id: p.index, data: -1, count: count}
		switch {
		case data.kind == vData:
			spec.keys = slices.Sorted(maps.Keys(data.set))
		case data.kind == vParam && c.params[data.obj].owner == p.owner:
			spec.data = c.params[data.obj].index
		default:
			c.fail(n, "cannot determine the data passed with the message parameter %s", id.obj.Name())
			return
		}
		if !slices.ContainsFunc(c.derived[p.owner], func(s sinkSpec) bool { return fmt.Sprint(s) == fmt.Sprint(spec) }) {
			c.derived[p.owner] = append(c.derived[p.owner], spec)
			c.changed = true
		}
	case vCarried:
		// Checked where the struct was filled in.
		_, dataField := carrierFields(id.obj.Type())
		sameStruct := data.kind == vCarried && data.obj == id.obj
		noData := data.kind == vData && len(data.set) == 0 && dataField == nil
		if !sameStruct && !noData {
			c.fail(n, "the message of %s is rendered without the data held with it", id.obj.Name())
		}
	case vIDs:
		if data.kind != vData {
			c.fail(n, "cannot determine the data passed with %v", slices.Sorted(maps.Keys(id.set)))
			return
		}
		for _, m := range slices.Sorted(maps.Keys(id.set)) {
			if m == "" {
				continue
			}
			used, ok := c.forms[m]
			if !ok {
				c.fail(n, "%q is not a message", m)
				continue
			}
			for _, f := range slices.Sorted(maps.Keys(used)) {
				if !data.set[f] && (f != "Count" || !count) {
					c.fail(n, "%q uses {{.%s}}, which this call does not pass", m, f)
				}
			}
			for _, f := range slices.Sorted(maps.Keys(data.set)) {
				if !used[f] && !slices.Contains(c.extra[MessageID(m)], f) {
					c.fail(n, "%q does not use {{.%s}}, which this call passes", m, f)
				}
			}
		}
	default:
		c.fail(n, "cannot determine which message this renders")
	}
}

func (c *messageChecker) block(fr *frame, list []ast.Stmt, paths []env) []env {
	for _, s := range list {
		paths = c.stmt(fr, s, paths)
		seen := map[string]bool{}
		var unique []env
		for _, e := range paths {
			var key []string
			for obj, v := range e {
				key = append(key, fmt.Sprint(obj.Pos(), v))
			}
			slices.Sort(key)
			if k := strings.Join(key, ";"); !seen[k] {
				seen[k] = true
				unique = append(unique, e)
			}
		}
		paths = unique
		if len(paths) > maxPaths {
			c.fail(s, "too many paths to follow")
			paths = paths[:maxPaths]
		}
	}
	return paths
}

func clone(paths []env) []env {
	out := make([]env, len(paths))
	for i, e := range paths {
		out[i] = maps.Clone(e)
	}
	return out
}

func (c *messageChecker) each(fr *frame, e ast.Expr, paths []env) {
	for _, p := range paths {
		c.eval(fr, e, p)
	}
}

func (c *messageChecker) stmt(fr *frame, s ast.Stmt, paths []env) []env {
	switch s := s.(type) {
	case nil:
	case *ast.BlockStmt:
		return c.block(fr, s.List, paths)
	case *ast.LabeledStmt:
		return c.stmt(fr, s.Stmt, paths)
	case *ast.ExprStmt:
		c.each(fr, s.X, paths)
		if call, ok := s.X.(*ast.CallExpr); ok {
			if id := calleeIdent(call); id != nil && id.Name == "panic" {
				return nil
			}
		}
	case *ast.DeferStmt:
		c.each(fr, s.Call, paths)
	case *ast.GoStmt:
		c.each(fr, s.Call, paths)
	case *ast.SendStmt:
		c.each(fr, s.Value, paths)
	case *ast.ReturnStmt:
		for _, p := range paths {
			var vals []value
			for _, r := range s.Results {
				vals = append(vals, c.eval(fr, r, p))
			}
			if fr.results != nil {
				*fr.results = append(*fr.results, vals)
			}
		}
		return nil
	case *ast.DeclStmt:
		for _, spec := range s.Decl.(*ast.GenDecl).Specs {
			vs, ok := spec.(*ast.ValueSpec)
			if !ok {
				continue
			}
			if len(vs.Values) > 0 {
				lhs := make([]ast.Expr, len(vs.Names))
				for i, n := range vs.Names {
					lhs[i] = n
				}
				c.assign(fr, lhs, vs.Values, paths)
				continue
			}
			for _, name := range vs.Names {
				obj := fr.info.Defs[name]
				for _, p := range paths {
					switch {
					case obj == nil:
					case c.isNamed(obj.Type(), "Data"):
						p[obj] = value{kind: vData}
					case c.isNamed(obj.Type(), "MessageID"):
						p[obj] = value{kind: vIDs, set: map[string]bool{"": true}}
					}
				}
			}
		}
	case *ast.AssignStmt:
		c.assign(fr, s.Lhs, s.Rhs, paths)
	case *ast.IfStmt:
		paths = c.stmt(fr, s.Init, paths)
		c.each(fr, s.Cond, paths)
		then := c.block(fr, s.Body.List, clone(paths))
		if s.Else == nil {
			return append(then, paths...)
		}
		return append(then, c.stmt(fr, s.Else, paths)...)
	case *ast.ForStmt:
		paths = c.stmt(fr, s.Init, paths)
		if s.Cond != nil {
			c.each(fr, s.Cond, paths)
		}
		body := c.block(fr, s.Body.List, clone(paths))
		return append(paths, c.stmt(fr, s.Post, body)...)
	case *ast.RangeStmt:
		c.each(fr, s.X, paths)
		return append(paths, c.block(fr, s.Body.List, clone(paths))...)
	case *ast.SwitchStmt:
		return c.switchStmt(fr, s, c.stmt(fr, s.Init, paths))
	case *ast.TypeSwitchStmt:
		paths = c.stmt(fr, s.Init, paths)
		out := clone(paths)
		for _, cc := range s.Body.List {
			out = append(out, c.block(fr, cc.(*ast.CaseClause).Body, clone(paths))...)
		}
		return out
	case *ast.SelectStmt:
		var out []env
		for _, cc := range s.Body.List {
			clause := cc.(*ast.CommClause)
			out = append(out, c.block(fr, clause.Body, c.stmt(fr, clause.Comm, clone(paths)))...)
		}
		return out
	case *ast.IncDecStmt, *ast.BranchStmt, *ast.EmptyStmt:
		// Jumps are not followed: the path goes on. jumps reports those for
		// which that could hide a problem.
	default:
		c.fail(s, "cannot follow this statement")
	}
	return paths
}

// switchStmt follows each case. A switch on a variable holding message ids
// narrows, in each case, what the variable may hold.
func (c *messageChecker) switchStmt(fr *frame, s *ast.SwitchStmt, paths []env) []env {
	var tag types.Object
	if s.Tag != nil {
		c.each(fr, s.Tag, paths)
		if id, ok := s.Tag.(*ast.Ident); ok {
			tag = fr.info.Uses[id]
		}
	}
	var out []env
	for _, p := range paths {
		tagged := tag != nil && p[tag].kind == vIDs
		rest := map[string]bool{}
		if tagged {
			rest = maps.Clone(p[tag].set)
		}
		hasDefault := false
		var fallback []ast.Stmt
		for _, cc := range s.Body.List {
			clause := cc.(*ast.CaseClause)
			if clause.List == nil {
				hasDefault, fallback = true, clause.Body
				continue
			}
			matched := map[string]bool{}
			for _, e := range clause.List {
				v := c.eval(fr, e, p)
				for id := range v.set {
					if tagged && p[tag].set[id] {
						matched[id] = true
						delete(rest, id)
					}
				}
			}
			branch := maps.Clone(p)
			if tagged {
				branch[tag] = value{kind: vIDs, set: matched}
			}
			out = append(out, c.block(fr, clause.Body, []env{branch})...)
		}
		branch := maps.Clone(p)
		if tagged {
			branch[tag] = value{kind: vIDs, set: rest}
		}
		if hasDefault {
			out = append(out, c.block(fr, fallback, []env{branch})...)
		} else {
			out = append(out, branch)
		}
	}
	return out
}

func (c *messageChecker) assign(fr *frame, lhs, rhs []ast.Expr, paths []env) {
	for _, p := range paths {
		vals := make([]value, len(lhs))
		switch {
		case len(lhs) == len(rhs):
			for i, r := range rhs {
				// A function literal held in a variable is a function of
				// its own: its parameters belong to the variable.
				if lit, ok := ast.Unparen(r).(*ast.FuncLit); ok {
					if id, ok := lhs[i].(*ast.Ident); ok {
						obj := fr.info.Defs[id]
						if obj == nil {
							obj = fr.info.Uses[id]
						}
						c.funcLit(fr, lit, obj, p)
						continue
					}
				}
				vals[i] = c.eval(fr, r, p)
			}
		default:
			if call, ok := ast.Unparen(rhs[0]).(*ast.CallExpr); ok {
				c.eval(fr, call, p)
				for i := range lhs {
					vals[i] = c.result(fr, call, i)
				}
			} else {
				vals[0] = c.eval(fr, rhs[0], p)
			}
		}
		for i, l := range lhs {
			switch l := ast.Unparen(l).(type) {
			case *ast.Ident:
				obj := fr.info.Defs[l]
				if obj == nil {
					obj = fr.info.Uses[l]
				}
				if obj != nil {
					p[obj] = vals[i]
				}
			case *ast.IndexExpr:
				c.eval(fr, l.Index, p)
				base, ok := l.X.(*ast.Ident)
				if !c.isNamed(fr.info.TypeOf(l.X), "Data") {
					continue
				}
				if !ok {
					c.fail(l, "cannot follow a write to data that is not a variable")
					continue
				}
				obj := fr.info.Uses[base]
				old, key := p[obj], fr.info.Types[l.Index].Value
				if old.kind != vData || key == nil {
					p[obj] = value{}
					continue
				}
				set := maps.Clone(old.set)
				if set == nil {
					set = map[string]bool{}
				}
				set[constant.StringVal(key)] = true
				p[obj] = value{kind: vData, set: set}
			case *ast.SelectorExpr:
				c.eval(fr, l.X, p)
				sel, ok := fr.info.Selections[l]
				if !ok {
					continue
				}
				idField, dataField := carrierFields(sel.Recv())
				switch {
				case sameField(sel.Obj(), idField):
					c.use(l, vals[i], value{kind: vData}, false)
				case sameField(sel.Obj(), dataField):
					c.fail(l, "data is set apart from its message")
				}
			}
		}
	}
}

func (c *messageChecker) funcLit(fr *frame, lit *ast.FuncLit, owner types.Object, p env) {
	if owner != nil {
		if sig, ok := fr.info.TypeOf(lit).(*types.Signature); ok {
			c.declareParams(owner, sig)
		}
	}
	c.block(&frame{info: fr.info}, lit.Body.List, []env{maps.Clone(p)})
}

// eval returns what the expression may hold, and checks the renderings and
// carriers inside it.
func (c *messageChecker) eval(fr *frame, e ast.Expr, p env) value {
	info := fr.info
	tv := info.Types[e]
	if tv.Value != nil && c.isNamed(tv.Type, "MessageID") {
		return value{kind: vIDs, set: map[string]bool{constant.StringVal(tv.Value): true}}
	}
	if tv.IsNil() {
		return value{kind: vData}
	}
	switch e := e.(type) {
	case *ast.ParenExpr:
		return c.eval(fr, e.X, p)
	case *ast.Ident:
		return c.object(info.Uses[e], p)
	case *ast.SelectorExpr:
		sel, ok := info.Selections[e]
		if !ok {
			return c.object(info.Uses[e.Sel], p)
		}
		base := c.eval(fr, e.X, p)
		if sel.Kind() != types.FieldVal {
			return value{}
		}
		if set, ok := base.fields[e.Sel.Name]; ok && base.kind == vTable {
			return value{kind: vIDs, set: set}
		}
		idField, dataField := carrierFields(sel.Recv())
		if x, ok := e.X.(*ast.Ident); ok && (sameField(sel.Obj(), idField) || sameField(sel.Obj(), dataField)) {
			return value{kind: vCarried, obj: info.Uses[x]}
		}
	case *ast.IndexExpr:
		base := c.eval(fr, e.X, p)
		c.eval(fr, e.Index, p)
		return base
	case *ast.UnaryExpr:
		return c.eval(fr, e.X, p)
	case *ast.StarExpr:
		c.eval(fr, e.X, p)
	case *ast.BinaryExpr:
		c.eval(fr, e.X, p)
		c.eval(fr, e.Y, p)
	case *ast.TypeAssertExpr:
		c.eval(fr, e.X, p)
	case *ast.SliceExpr:
		c.eval(fr, e.X, p)
	case *ast.KeyValueExpr:
		c.eval(fr, e.Value, p)
	case *ast.FuncLit:
		c.funcLit(fr, e, nil, p)
	case *ast.CompositeLit:
		return c.composite(fr, e, p)
	case *ast.CallExpr:
		return c.call(fr, e, p)
	}
	return value{}
}

func (c *messageChecker) object(obj types.Object, p env) value {
	if v, ok := p[obj]; ok {
		return v
	}
	if _, ok := c.params[obj]; ok {
		return value{kind: vParam, obj: obj}
	}
	if v, ok := obj.(*types.Var); ok {
		if d := c.vars[v]; d != nil && !c.busy[v] {
			c.busy[v] = true
			defer delete(c.busy, v)
			return c.eval(&frame{info: d.info}, d.expr, env{})
		}
	}
	return value{}
}

func (c *messageChecker) composite(fr *frame, lit *ast.CompositeLit, p env) value {
	t := fr.info.TypeOf(lit)
	c.visited[lit] = true
	if c.isNamed(t, "Data") {
		keys := map[string]bool{}
		known := true
		for _, el := range lit.Elts {
			kv := el.(*ast.KeyValueExpr)
			c.eval(fr, kv.Value, p)
			if k := fr.info.Types[kv.Key].Value; k != nil {
				keys[constant.StringVal(k)] = true
			} else {
				known = false
			}
		}
		if !known {
			return value{}
		}
		return value{kind: vData, set: keys}
	}

	under := t.Underlying()
	if ptr, ok := under.(*types.Pointer); ok {
		under = ptr.Elem().Underlying()
	}
	s, isStruct := under.(*types.Struct)
	values := map[string]value{}
	union := value{kind: vTable, set: map[string]bool{}, fields: map[string]map[string]bool{}}
	ids := 0
	for i, el := range lit.Elts {
		name := ""
		if kv, ok := el.(*ast.KeyValueExpr); ok {
			el = kv.Value
			if key, ok := kv.Key.(*ast.Ident); ok && isStruct {
				name = key.Name
			} else {
				c.eval(fr, kv.Key, p)
			}
		} else if isStruct {
			name = s.Field(i).Name()
		}
		v := c.eval(fr, el, p)
		values[name] = v
		switch v.kind {
		case vIDs:
			ids++
			if isStruct {
				union.fields[name] = v.set
			} else {
				maps.Copy(union.set, v.set)
			}
		case vTable:
			ids++
			for f, set := range v.fields {
				if union.fields[f] == nil {
					union.fields[f] = map[string]bool{}
				}
				maps.Copy(union.fields[f], set)
			}
		}
	}

	if idField, dataField := carrierFields(t); idField != nil {
		id, ok := values[idField.Name()]
		if !ok {
			return value{}
		}
		data := value{kind: vData}
		if dataField != nil {
			if v, ok := values[dataField.Name()]; ok {
				data = v
			}
		}
		c.use(lit, id, data, false)
		return value{}
	}
	if ids == 0 {
		return value{}
	}
	if !isStruct && len(union.fields) == 0 {
		return value{kind: vIDs, set: union.set}
	}
	return union
}

func (c *messageChecker) call(fr *frame, call *ast.CallExpr, p env) value {
	if fr.info.Types[call.Fun].IsType() {
		return c.eval(fr, call.Args[0], p)
	}
	c.eval(fr, call.Fun, p)
	c.removal(fr.info, call)
	args := make([]value, len(call.Args))
	for i, a := range call.Args {
		args[i] = c.eval(fr, a, p)
	}
	if id := calleeIdent(call); id != nil {
		for _, s := range c.specs(fr.info.Uses[id]) {
			c.visited[call] = true
			if s.id >= len(args) || s.data >= len(args) {
				c.fail(call, "cannot match the arguments of this call")
				continue
			}
			data := value{kind: vData, set: map[string]bool{}}
			for _, k := range s.keys {
				data.set[k] = true
			}
			if s.data >= 0 {
				data = args[s.data]
			}
			count := s.count
			if s.countArg > 0 {
				count = !fr.info.Types[call.Args[s.countArg]].IsNil()
			}
			c.use(call, args[s.id], data, count)
		}
	}
	return c.result(fr, call, 0)
}

// removal reports taking entries out of message data or out of a table of
// messages, which the check does not follow.
func (c *messageChecker) removal(info *types.Info, call *ast.CallExpr) {
	id := calleeIdent(call)
	if id == nil || len(call.Args) == 0 {
		return
	}
	switch obj := info.Uses[id].(type) {
	case *types.Builtin:
		if obj.Name() != "delete" && obj.Name() != "clear" {
			return
		}
	case *types.Func:
		if obj.Pkg() == nil || obj.Pkg().Path() != "maps" || obj.Name() != "DeleteFunc" {
			return
		}
	default:
		return
	}
	if t := info.TypeOf(call.Args[0]); c.isNamed(t, "Data") || c.isTable(t) {
		c.fail(call, "cannot follow %s on message data or a table of messages", id.Name)
	}
}

// result is what the i-th result of a call may hold, for a call that returns
// a message id: the ids of every return of the function, or of every
// implementation of the interface method.
func (c *messageChecker) result(fr *frame, call *ast.CallExpr, i int) value {
	id := calleeIdent(call)
	if id == nil {
		return value{}
	}
	fn, ok := fr.info.Uses[id].(*types.Func)
	if !ok {
		return value{}
	}
	results := fn.Type().(*types.Signature).Results()
	if i >= results.Len() || !c.isNamed(results.At(i).Type(), "MessageID") {
		return value{}
	}
	fns := []*types.Func{fn.Origin()}
	if recv := fn.Signature().Recv(); recv != nil && types.IsInterface(recv.Type()) {
		fns = c.implementations(fn)
	}
	out := value{kind: vIDs, set: map[string]bool{}}
	for _, f := range fns {
		v := c.summary(f, i)
		if v.kind != vIDs {
			return value{}
		}
		maps.Copy(out.set, v.set)
	}
	if len(fns) == 0 {
		return value{}
	}
	return out
}

func (c *messageChecker) summary(fn *types.Func, i int) value {
	if got, ok := c.returns[fn]; ok {
		if i < len(got) {
			return got[i]
		}
		return value{}
	}
	d := c.decls[fn]
	if d == nil || d.decl.Body == nil || c.busy[fn] {
		return value{}
	}
	c.busy[fn] = true
	defer delete(c.busy, fn)
	var results [][]value
	c.block(&frame{info: d.info, results: &results}, d.decl.Body.List, []env{{}})
	n := fn.Type().(*types.Signature).Results().Len()
	out := make([]value, n)
	for j := range out {
		out[j] = value{kind: vIDs, set: map[string]bool{}}
		for _, r := range results {
			if len(r) != n || r[j].kind != vIDs {
				out[j] = value{}
				break
			}
			maps.Copy(out[j].set, r[j].set)
		}
	}
	c.returns[fn] = out
	return out[i]
}

// TestPlaceholderCalls: every call of the module passes the placeholders its
// message uses, and no other.
func TestPlaceholderCalls(t *testing.T) {
	root, err := filepath.Abs(filepath.Join("..", ".."))
	require.NoError(t, err)
	problems := checkPlaceholderCalls(t, root, "./...")
	assert.Empty(t, problems, "%s", strings.Join(problems, "\n"))
}

// The check fails on calls that are wrong, and on calls it cannot work out.
func TestPlaceholderCallsCatchBrokenCalls(t *testing.T) {
	root, err := filepath.Abs(filepath.Join("..", ".."))
	require.NoError(t, err)
	problems := checkPlaceholderCalls(t, root, "./internal/i18n/testdata/broken")
	all := strings.Join(problems, "\n")
	for name, want := range map[string]string{
		"missing key":             `"mail.link_line" uses {{.Link}}, which this call does not pass`,
		"misspelled key":          `"mail.link_line" does not use {{.Lnik}}, which this call passes`,
		"no data":                 `"schedule.until" uses {{.Date}}`,
		"no count":                `"mail.invite.body" uses {{.Count}}`,
		"id from a string":        "cannot determine which message this renders",
		"data from a function":    "cannot determine the data passed with",
		"renderer passed around":  "used without being called",
		"through a helper":        `"schedule.at" uses {{.Time}}`,
		"held in a struct":        `"schedule.once.on" uses {{.Date}}`,
		"one branch without data": `"schedule.once.by" uses {{.Date}}`,
		"through an interface":    `"error.too_many_pictures.limit" uses {{.Max}}`,
		"method of a generic":     `"schedule.once.on_at" uses {{.Time}}`,
		"generic function":        `"schedule.once.by_at" uses {{.Time}}`,
		"delete on data":          "cannot follow delete on message data",
		"break past a change":     "cannot follow break past a change",
		"continue past a change":  "cannot follow continue past a change",
		"fallthrough":             "cannot follow fallthrough",
		"write to a table":        "cannot follow a write to a table of messages",
	} {
		assert.Contains(t, all, want, name)
	}
}
